"""Run the SQL validation suite and write the results as Markdown and CSV.

Usage (from any folder):
    py -3.13 run_validation.py <database> [--server localhost\\SQLEXPRESS]

Example:
    py -3.13 run_validation.py HospitalDB

Needs pyodbc, "ODBC Driver 17 for SQL Server" and a Windows login that can read
the database. The checks are in validation_checks.sql, next to this script.
Results go to sql_results/.

Read-only: before connecting, the runner refuses any check that is not a single
SELECT (or WITH ... SELECT) statement. The connection is also opened with
readonly=True and rolled back at the end, but the driver treats that flag as a
hint only, so the statement guard is the real protection. To rule out changes
altogether, run it with a login that only has SELECT permission.

Exit code: 0 if every check returns the number of rows recorded in its
KNOWN_ROWS line, 1 if any differs or fails to run, 2 if the suite could not be
run at all (refused statement, bad header or no database connection).
"""

import argparse
import csv
import datetime as dt
import decimal
import json
import re
import sys
import time
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
RESULTS_DIR = HERE.parent / "sql_results"
SAMPLE_ROWS = 5
FIELDS = ("CHECK", "NAME", "TYPE", "RULE", "WHY", "EXPECTED", "KNOWN_ROWS", "SOURCE")
STATUS_ORDER = ("PASS", "FAIL", "WARN", "INFO", "ERROR")

# Words that have no place in a read-only check. The list is deliberately broad:
# T-SQL does not require a semicolon between statements, so a second statement
# can follow a SELECT directly. (This also rules out OFFSET ... FETCH NEXT.)
FORBIDDEN = frozenset("""
    ADD ALTER BACKUP BEGIN BULK CHECKPOINT CLOSE COMMIT CONVERSATION CREATE DBCC
    DEALLOCATE DECLARE DELETE DENY DIALOG DISABLE DROP DUMP ENABLE EXEC EXECUTE
    FETCH GO GOTO GRANT IF INSERT INTO KILL LINENO LOAD MERGE NEXT OPEN
    OPENDATASOURCE OPENQUERY OPENROWSET PRINT RAISERROR READTEXT RECEIVE
    RECONFIGURE RESTORE RETURN REVERT REVOKE ROLLBACK SAVE SEND SET SETUSER
    SHUTDOWN THROW TRUNCATE UPDATE UPDATETEXT USE WAITFOR WHILE WRITETEXT
""".split())


class SuiteError(Exception):
    """The .sql files cannot be run as they are."""


# Reading the .sql files

PLAIN_TOKEN = re.compile(
    r"(?P<space>\s+)"
    r"|(?P<line_comment>--[^\r\n]*)"
    r"|(?P<string>'(?:[^']|'')*')"
    r"|(?P<quoted>\"(?:[^\"]|\"\")*\"|\[(?:[^\]]|\]\])*\])"
    r"|(?P<number>0[xX][0-9A-Fa-f]*|\d+(?:\.\d*)?(?:[eE][+-]?\d+)?)"
    r"|(?P<word>[^\W\d][\w@#$]*|[@#][\w@#$]*)"
    r"|(?P<punct>.)",
    re.DOTALL,
)


def tokenize(sql, filename):
    """Split T-SQL into (kind, text, start, end), so that words inside comments
    and string literals are never mistaken for code."""
    tokens = []
    pos = 0
    while pos < len(sql):
        if sql.startswith("/*", pos):
            # T-SQL block comments can be nested.
            depth, end = 1, pos + 2
            while depth:
                mark = re.compile(r"/\*|\*/").search(sql, end)
                if not mark:
                    raise SuiteError(f"{filename}: unterminated /* comment")
                depth += 1 if mark.group() == "/*" else -1
                end = mark.end()
            tokens.append(("block_comment", sql[pos:end], pos, end))
        else:
            match = PLAIN_TOKEN.match(sql, pos)
            kind, text, end = match.lastgroup, match.group(), match.end()
            if kind == "punct" and text in "'\"[":
                raise SuiteError(f"{filename}: unterminated string or quoted name")
            tokens.append((kind, text, pos, end))
        pos = end
    return tokens


def is_code(token):
    return token[0] not in ("space", "line_comment", "block_comment")


def is_header(token):
    return token[0] == "block_comment" and token[1][2:].lstrip().startswith("CHECK:")


def parse_header(comment, filename):
    fields, current = {}, None
    for line in comment[2:-2].splitlines():
        match = re.match(rf"\s*({'|'.join(FIELDS)}):\s*(.*)$", line)
        if match:
            current = match.group(1)
            fields[current] = match.group(2).strip()
        elif current and line.strip():
            fields[current] = f"{fields[current]} {line.strip()}"
    label = fields.get("CHECK", "?")
    missing = [name for name in FIELDS if not fields.get(name)]
    if missing:
        raise SuiteError(f"{filename}: check {label} is missing {', '.join(missing)}")
    if fields["TYPE"] not in ("RULE", "THRESHOLD", "INFO"):
        raise SuiteError(f"{filename}: check {label} has unknown TYPE {fields['TYPE']}")
    if not fields["KNOWN_ROWS"].isdigit():
        raise SuiteError(f"{filename}: check {label} KNOWN_ROWS is not a whole number")
    return fields


def guard_preamble(tokens, filename):
    """Before the first check only 'USE <database>;' and 'GO' are allowed."""
    words = [t[1].upper() if t[0] == "word" else t[1] for t in tokens if is_code(t)]
    i = 0
    while i < len(words):
        if words[i] == "GO":
            i += 1
        elif words[i] == "USE" and i + 2 < len(words) and words[i + 2] == ";":
            i += 3
        else:
            raise SuiteError(
                f"{filename}: refused. Only USE and GO may appear before the first "
                f"check, found '{words[i]}'"
            )


def guard_statement(tokens, filename, label):
    """Refuse anything that is not exactly one SELECT or WITH ... SELECT."""

    def refuse(reason):
        raise SuiteError(f"{filename}: check {label} refused: {reason}")

    code = [t for t in tokens if is_code(t)]
    if not code:
        refuse("there is no statement under the header")
    words = [t[1].upper() if t[0] == "word" else None for t in code]
    if words[0] not in ("SELECT", "WITH"):
        refuse(f"a check must start with SELECT or WITH, not '{code[0][1]}'")
    for word in words:
        if word in FORBIDDEN:
            refuse(f"{word} is not allowed")
    semicolons = [i for i, t in enumerate(code) if t[1] == ";"]
    if semicolons != [len(code) - 1]:
        refuse("it must be one statement ending in one semicolon, with nothing after it")

    depth, main_selects = 0, 0
    for i, token in enumerate(code):
        if token[1] == "(":
            depth += 1
        elif token[1] == ")":
            depth -= 1
            if depth < 0:
                refuse("unbalanced brackets")
        elif depth == 0 and words[i] == "SELECT":
            before = words[max(0, i - 2):i]
            joined = before and (
                before[-1] in ("UNION", "EXCEPT", "INTERSECT")
                or before == ["UNION", "ALL"]
            )
            if not joined:
                main_selects += 1
    if depth != 0:
        refuse("unbalanced brackets")
    if main_selects != 1:
        refuse("it contains more than one SELECT statement")


def load_checks(path):
    if not path.exists():
        raise SuiteError(f"{path.name} was not found next to the runner.")
    checks, seen = [], set()
    sql = path.read_text(encoding="utf-8-sig")
    tokens = tokenize(sql, path.name)
    starts = [i for i, t in enumerate(tokens) if is_header(t)]
    if not starts:
        raise SuiteError(f"{path.name}: no checks found")
    guard_preamble(tokens[: starts[0]], path.name)
    for start, stop in zip(starts, starts[1:] + [len(tokens)]):
        fields = parse_header(tokens[start][1], path.name)
        body = tokens[start + 1 : stop]
        guard_statement(body, path.name, fields["CHECK"])
        if fields["CHECK"] in seen:
            raise SuiteError(f"{path.name}: duplicate check ID {fields['CHECK']}")
        seen.add(fields["CHECK"])
        code = [t for t in body if is_code(t)]
        checks.append(
            {
                "id": fields["CHECK"],
                "category": "After load",
                "name": fields["NAME"],
                "type": fields["TYPE"],
                "rule": fields["RULE"],
                "why": fields["WHY"],
                "expected": fields["EXPECTED"],
                "known_rows": int(fields["KNOWN_ROWS"]),
                "sql": sql[code[0][2] : code[-1][3]],
            }
        )
    return checks


# Running

def connect(server, database):
    try:
        import pyodbc
    except ImportError:
        raise SuiteError("pyodbc is not installed. Run: py -3.13 -m pip install pyodbc")

    def braced(value):
        return "{" + value.replace("}", "}}") + "}"

    connection_string = (
        "DRIVER={ODBC Driver 17 for SQL Server};"
        f"SERVER={braced(server)};DATABASE={braced(database)};Trusted_Connection=yes;"
    )
    try:
        connection = pyodbc.connect(
            connection_string, autocommit=False, readonly=True, timeout=10
        )
    except pyodbc.Error as error:
        raise SuiteError(
            f"Cannot connect to database '{database}' on server '{server}'.\n"
            "Check that SQL Server is running, the names are right and your Windows "
            f"login can read the database.\nDriver message: {error}"
        )
    connection.timeout = 120  # seconds per query
    return connection


def text(value):
    if value is None:
        return "NULL"
    if isinstance(value, dt.datetime):
        return value.strftime("%Y-%m-%d %H:%M")
    if isinstance(value, dt.time):
        return value.strftime("%H:%M")
    if isinstance(value, decimal.Decimal):
        return format(value, "f")
    return str(value)


def run_check(connection, check):
    started = time.perf_counter()
    result = dict(check, rows=None, columns=[], sample=[], error="")
    try:
        cursor = connection.cursor()
        cursor.execute(check["sql"])
        result["columns"] = [column[0] for column in cursor.description]
        rows = cursor.fetchall()
        cursor.close()
        result["rows"] = len(rows)
        result["sample"] = [[text(v) for v in row] for row in rows[:SAMPLE_ROWS]]
    except Exception as error:  # report the failed check and carry on
        result["error"] = str(error)
    result["seconds"] = time.perf_counter() - started

    if result["error"]:
        result["status"] = "ERROR"
    elif check["type"] == "INFO":
        result["status"] = "INFO"
    elif result["rows"] == 0:
        result["status"] = "PASS"
    else:
        result["status"] = "FAIL" if check["type"] == "RULE" else "WARN"
    result["matches_known"] = result["rows"] == check["known_rows"]
    return result


# Writing the results

def cell(value):
    return str(value).replace("|", "\\|").replace("\r", " ").replace("\n", " ")


def table(columns, rows):
    lines = [
        "| " + " | ".join(cell(c) for c in columns) + " |",
        "|" + "---|" * len(columns),
    ]
    lines += ["| " + " | ".join(cell(v) for v in row) + " |" for row in rows]
    return lines


def write_csv(path, results):
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(
            ["id", "category", "name", "rule", "rows", "known_rows", "status",
             "matches_known", "seconds", "first_rows"]
        )
        for r in results:
            sample = [dict(zip(r["columns"], row)) for row in r["sample"]]
            writer.writerow(
                [r["id"], r["category"], r["name"], r["rule"],
                 "" if r["rows"] is None else r["rows"], r["known_rows"], r["status"],
                 "yes" if r["matches_known"] else "no", f"{r['seconds']:.2f}",
                 json.dumps(sample, ensure_ascii=False)]
            )


def write_markdown(path, results, total_seconds):
    counts = Counter(r["status"] for r in results)
    changed = [r["id"] for r in results if not r["matches_known"]]
    lines = [
        "# Validation results",
        "",
        "Written by `run_validation.py`. These checks confirm the load and the views. The data "
        "itself is checked by the notebooks before loading.",
        "",
        "## Summary",
        "",
        f"- Run date: {dt.date.today().isoformat()}",
        f"- Checks run: {len(results)} in {total_seconds:.1f} seconds",
        "- Compared with the recorded row counts: "
        + ("every check matches" if not changed else "differs for " + ", ".join(changed)),
        "",
    ]
    lines += table(["Status", "Checks"], [[s, counts.get(s, 0)] for s in STATUS_ORDER])
    lines += [
        "",
        "PASS: no rows. FAIL: rows break a written or logical rule. WARN: rows cross a "
        "judgement threshold set by this suite. INFO: a report, not a test. ERROR: the "
        "query did not run.",
        "",
        "## All checks",
        "",
    ]
    lines += table(
        ["ID", "Category", "Check", "Status", "Rows", "Known rows", "Matches"],
        [
            [r["id"], r["category"], r["name"], r["status"],
             "-" if r["rows"] is None else r["rows"], r["known_rows"],
             "yes" if r["matches_known"] else "**no**"]
            for r in results
        ],
    )
    if any(r["status"] != "PASS" for r in results):
        lines += ["", "## Findings and reports", ""]
    for r in results:
        if r["status"] == "PASS":
            continue
        lines += [
            f"### {r['id']}: {r['name']}",
            "",
            f"**{r['status']}**, "
            + ("did not run" if r["rows"] is None else f"{r['rows']} row(s)")
            + f" (known: {r['known_rows']})",
            "",
            f"**Rule.** {r['rule']}",
            "",
            f"**Why it matters.** {r['why']}",
            "",
            f"**Expected.** {r['expected']}",
            "",
        ]
        if r["error"]:
            lines += ["```", r["error"], "```", ""]
        elif r["sample"]:
            if r["rows"] > len(r["sample"]):
                lines += [f"First {len(r['sample'])} of {r['rows']} rows:", ""]
            lines += table(r["columns"], r["sample"]) + [""]
        else:
            lines += ["No rows returned.", ""]
    path.write_text("\n".join(lines).rstrip() + "\n", encoding="utf-8", newline="\n")


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("database", help="name of the database to validate")
    parser.add_argument("--server", default=r"localhost\SQLEXPRESS",
                        help=r"SQL Server instance (default: localhost\SQLEXPRESS)")
    args = parser.parse_args()

    try:
        checks = load_checks(HERE / "validation_checks.sql")  # every statement is checked first
        connection = connect(args.server, args.database)
    except SuiteError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 2

    started = time.perf_counter()
    results = []
    try:
        for check in checks:
            result = run_check(connection, check)
            results.append(result)
            note = "" if result["matches_known"] else f"  <- known: {result['known_rows']}"
            rows = "-" if result["rows"] is None else result["rows"]
            print(f"{result['id']:4} {result['status']:5} {rows:>6} rows "
                  f"{result['seconds']:6.2f}s  {result['name']}{note}")
            if result["error"]:
                print(f"     {result['error']}")
    finally:
        connection.rollback()
        connection.close()
    total_seconds = time.perf_counter() - started

    RESULTS_DIR.mkdir(exist_ok=True)
    write_markdown(RESULTS_DIR / "validation_results.md", results, total_seconds)
    write_csv(RESULTS_DIR / "validation_results.csv", results)

    counts = Counter(r["status"] for r in results)
    changed = sum(not r["matches_known"] for r in results)
    print()
    print(", ".join(f"{s} {counts.get(s, 0)}" for s in STATUS_ORDER)
          + f" | {len(results)} checks in {total_seconds:.1f}s")
    print(f"Checks differing from their known row count: {changed}")
    print("Results written to sql_results/validation_results.md and .csv")
    return 1 if changed else 0


if __name__ == "__main__":
    sys.exit(main())

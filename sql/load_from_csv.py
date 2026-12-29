"""Build the hospital database from the CSV files in data/csv/.

Usage, from the repository root:
    py -3.13 sql/load_from_csv.py HospitalDB [--server NAME]

It creates the database, loads the 14 tables and creates the views. It stops if the
database already exists. The default server is localhost\\SQLEXPRESS.
"""
import argparse
import csv
import re
import sys
from pathlib import Path

import pyodbc

REPO = Path(__file__).resolve().parents[1]

# Parent tables come first, so every foreign key finds the row it points to.
TABLES = [
    "Department", "Medicine", "Patient", "Doctor", "Doctor_Schedule", "Staff", "Staff_Shift",
    "Room", "Appointment", "Medical_Record", "Room_Assignment", "Billing",
    "Billing_Line_Item", "Prescription",
]


def run_script(cursor, path, database):
    """Run a .sql file one GO block at a time, using the chosen database name."""
    script = path.read_text(encoding="utf-8-sig").replace("HospitalDB", database)
    for block in re.split(r"(?im)^\s*GO\s*$", script):
        if block.strip():
            cursor.execute(block)
            while cursor.nextset():  # go through every statement, so no error is missed
                pass


def load_table(cursor, table):
    """Insert one CSV file, keeping its IDs. An empty field becomes NULL."""
    with (REPO / "data" / "csv" / f"{table}.csv").open(encoding="utf-8", newline="") as handle:
        header, *rows = csv.reader(handle)
    rows = [[value or None for value in row] for row in rows]
    marks = ", ".join("?" * len(header))
    cursor.execute(f"SET IDENTITY_INSERT {table} ON")
    cursor.executemany(f"INSERT INTO {table} ({', '.join(header)}) VALUES ({marks})", rows)
    cursor.execute(f"SET IDENTITY_INSERT {table} OFF")

    loaded = cursor.execute(f"SELECT COUNT(*) FROM {table}").fetchval()
    if loaded != len(rows):
        sys.exit(f"{table}: the file has {len(rows)} rows but the table has {loaded}.")
    print(f"{table:<18} {loaded:>7,} rows")


def main():
    parser = argparse.ArgumentParser(description="Build the hospital database from data/csv/.")
    parser.add_argument("database", help="name of the database to create")
    parser.add_argument("--server", default=r"localhost\SQLEXPRESS")
    args = parser.parse_args()
    database = args.database
    if not re.fullmatch(r"[A-Za-z_]\w*", database):
        sys.exit("Use only letters, digits and underscores in the database name.")

    connection = pyodbc.connect(
        f"DRIVER={{ODBC Driver 17 for SQL Server}};SERVER={args.server};Trusted_Connection=yes;",
        autocommit=True,
    )
    cursor = connection.cursor()
    cursor.fast_executemany = True

    if cursor.execute("SELECT DB_ID(?)", database).fetchval():
        sys.exit(f"{database} already exists. Nothing was changed.")

    run_script(cursor, REPO / "sql" / "schema.sql", database)
    connection.autocommit = False  # saving once at the end is much faster than after every row
    for table in TABLES:
        load_table(cursor, table)
    connection.commit()
    connection.autocommit = True
    run_script(cursor, REPO / "sql" / "views.sql", database)
    print(f"{database} is ready.")


if __name__ == "__main__":
    main()

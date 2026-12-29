# Validation results

Written by `run_validation.py`. These checks confirm the load and the views. The data itself is checked by the notebooks before loading.

## Summary

- Run date: 2026-12-29
- Checks run: 3 in 0.2 seconds
- Compared with the recorded row counts: every check matches

| Status | Checks |
|---|---|
| PASS | 3 |
| FAIL | 0 |
| WARN | 0 |
| INFO | 0 |
| ERROR | 0 |

PASS: no rows. FAIL: rows break a written or logical rule. WARN: rows cross a judgement threshold set by this suite. INFO: a report, not a test. ERROR: the query did not run.

## All checks

| ID | Category | Check | Status | Rows | Known rows | Matches |
|---|---|---|---|---|---|---|
| V01 | After load | Every table holds the published number of rows | PASS | 0 | 0 | yes |
| V02 | After load | Constraints are enabled and trusted | PASS | 0 | 0 | yes |
| V19 | After load | The views agree with the tables they summarise | PASS | 0 | 0 | yes |

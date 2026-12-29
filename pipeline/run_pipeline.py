"""
HospitalDB Pipeline Runner
Generates and checks the CSV files. 

Usage (from the pipeline/ folder):
    py -3.13 run_pipeline.py x
        where x: 0-10 
        runs the notebook at x through the last notebook (10). 

"""

import os
import sys
import subprocess
import time
import traceback
import platform
import nbformat
from pathlib import Path

# Path setup
SCRIPT_DIR    = Path(__file__).resolve().parent          # pipeline/
NOTEBOOKS_DIR = SCRIPT_DIR / "notebooks"                 # pipeline/notebooks/

# Notebook numbers and file names
NOTEBOOKS = {
    0:  "00_formulary_prep",
    1:  "01_reference_tables",
    2:  "02_patients",
    3:  "03_doctors_staff",
    4:  "04_rooms",
    5:  "05_appointments",
    6:  "06_medical_records",
    7:  "07_room_assignments",
    8:  "08_billing",
    9:  "09_prescriptions",
    10: "10_validation",
}


def run_notebook(nb_path: Path) -> str | None:
    """Execute one notebook with nbconvert. Return the error text, or None if it passed."""
    cmd = [
        sys.executable, "-m", "nbconvert",
        "--to", "notebook",
        "--execute",
        "--inplace",
        "--ExecutePreprocessor.timeout=600",
        str(nb_path),
    ]

    try:
        # Give an ID to any cell that has none
        nb = nbformat.read(str(nb_path), as_version=4)
        nbformat.validate(nb)
        nbformat.write(nb, str(nb_path))

        proc = subprocess.run(
            cmd,
            capture_output=True,
            encoding="utf-8",
            errors="replace",
            env={**os.environ, "PYTHONIOENCODING": "utf-8"},
            cwd=str(NOTEBOOKS_DIR),
        )
    except Exception:
        return traceback.format_exc()

    if proc.returncode != 0:
        return proc.stderr or f"nbconvert exited with code {proc.returncode}"
    return None


def main() -> None:
    # Error text can hold characters the terminal cannot show
    sys.stdout.reconfigure(errors="replace")

    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)

    try:
        start = int(sys.argv[1])
    except ValueError:
        print(f"ERROR: argument must be an integer, got: {sys.argv[1]!r}")
        sys.exit(1)

    if start not in NOTEBOOKS:
        print(f"ERROR: start notebook must be 0-10, got: {start}")
        sys.exit(1)

    print(f"HospitalDB Pipeline: starting from notebook {start:02d}")
    print(f"Python     : {platform.python_version()}")
    print()

    total = 0.0
    for nb_num in (n for n in sorted(NOTEBOOKS) if n >= start):
        nb_stem = NOTEBOOKS[nb_num]
        print(f"[{nb_num:02d}] Running {nb_stem} ...", end=" ", flush=True)

        began = time.perf_counter()
        error = run_notebook(NOTEBOOKS_DIR / f"{nb_stem}.ipynb")
        runtime = time.perf_counter() - began
        total += runtime

        print(f"{'PASS' if error is None else 'FAIL'}  ({runtime:.1f}s)")

        if error is not None:
            print()
            print(error)
            print(f"PIPELINE STOPPED: {nb_stem} failed.")
            print(f"Re-run: py -3.13 run_pipeline.py {nb_num}")
            print(f"Total time: {total:.1f}s.")
            sys.exit(1)

    print()
    print(f"All notebooks passed in {total:.1f}s.")


if __name__ == "__main__":
    main()

"""Shared helpers for the data generation notebooks."""
import csv
from pathlib import Path

import pandas as pd

from rules import KNOWN_FAULTS, RULES

PIPELINE_DIR = Path(__file__).resolve().parent #abs path to the pipeline directory
CSV_DIR = PIPELINE_DIR / "output" / "csv" # Directory for saving generated CSV files
CHECKS_CSV = PIPELINE_DIR.parent / "data" / "check_results.csv" # File for saving check results
PUBLISHED_DIR = PIPELINE_DIR.parent / "data" / "csv" # Directory of the published CSV files

# Table : ( ID of table's first row, Table Attributes)
TABLES = {
    "Department": (28, "DepartmentID DepartmentName Location PhoneExtension"),
    "Medicine": (169, "MedicineID MedicineName Manufacturer StockQuantity Price"),
    "Patient": (951, "PatientID FirstName LastName DateOfBirth Gender Address PhoneNumber "
                     "Email EmergencyContactName EmergencyContactPhone"),
    "Doctor": (91, "DoctorID FirstName LastName Specialization PhoneNumber Email DepartmentID"),
    "Doctor_Schedule": (409, "ScheduleID DoctorID DayOfWeek StartTime EndTime IsActive"),
    "Staff": (163, "StaffID FirstName LastName Role DepartmentID PhoneNumber Email"),
    "Staff_Shift": (817, "ShiftID StaffID DayOfWeek StartTime EndTime ShiftType"),
    "Room": (94, "RoomID RoomNumber DepartmentID RoomType Capacity"),
    "Appointment": (9681, "AppointmentID PatientID DoctorID DepartmentID AppointmentDate "
                          "AppointmentTime Status"),
    "Medical_Record": (9519, "RecordID AppointmentID VisitDate Diagnosis TreatmentPlan Prescription"),
    "Room_Assignment": (3575, "AssignmentID RoomID AppointmentID AdmissionDatetime DischargeDatetime"),
    "Billing": (11569, "BillingID AppointmentID TotalAmount PaymentStatus PaymentDate PaymentMethod"),
    "Billing_Line_Item": (26615, "LineItemID BillingID ServiceType Description Amount"),
    "Prescription": (12668, "PrescriptionID RecordID MedicineID Dosage Frequency Duration"),
}


def csv_text(column, value):
    """Convert a value to text with the right formatting before it is written to a CSV."""
    if value is None or pd.isna(value):
        return ""
    if column in ("Price", "TotalAmount", "Amount"):
        return f"{value:.2f}"
    if column in ("StartTime", "EndTime"):
        return f"{value}:00"
    if column.endswith("Datetime"):
        return value.strftime("%Y-%m-%d %H:%M:%S")
    return str(value)


def save_table(table, rows):
    """Write the table's CSV, giving each row an ID. Return the IDs for other tables' key references."""
    first_id, columns = TABLES[table]
    key, *columns = columns.split()
    ids = list(range(first_id, first_id + len(rows)))
    CSV_DIR.mkdir(parents=True, exist_ok=True)
    with (CSV_DIR / f"{table}.csv").open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow([key, *columns])
        for row_id, row in zip(ids, rows):
            writer.writerow([row_id, *(csv_text(c, row[c]) for c in columns)])
    print(f"Saved {table}.csv: {len(rows):,} rows")
    return ids


def read_table(table):
    """Load a table from its CSV file, formatting date columns correctly."""
    df = pd.read_csv(CSV_DIR / f"{table}.csv", dtype={"PhoneExtension": str, "RoomNumber": str})
    for column in df.columns:
        if column.endswith(("Date", "Datetime", "DateOfBirth")):
            df[column] = pd.to_datetime(df[column])
    return df


def save_result(result):
    """Add one result to check_results.csv, replacing an earlier one for the same check."""
    results = {}
    if CHECKS_CSV.exists():
        with CHECKS_CSV.open(encoding="utf-8", newline="") as handle:
            results = {row[0]: row for row in list(csv.reader(handle))[1:]}
    results[result[0]] = result
    CHECKS_CSV.parent.mkdir(parents=True, exist_ok=True)
    with CHECKS_CSV.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(["check", "name", "status", "rows", "known_rows"])
        writer.writerows(results[key] for key in sorted(results))


def check(check_id, bad_rows):
    """A rule check should find 0 bad rows, or the number in KNOWN_FAULTS.
    Otherwise, raise an AssertionError with the check ID and rule name."""

    name = RULES[check_id]
    known = KNOWN_FAULTS.get(check_id, 0)
    found = len(bad_rows)

    if found != known:
        status = "FAIL"
    elif known:
        status = "KNOWN FAULT"
    else:
        status = "PASS"

    print(f"{check_id}  {status:<11} {found:>4} rows  {name}")
    save_result([check_id, name, status, found, known])
    if status == "FAIL":
        print(bad_rows.head())
        raise AssertionError(f"{check_id} returned {found} rows, expected {known}: {name}")

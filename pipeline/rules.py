"""Hospital rules shared by the data generation notebooks and their checks."""
from datetime import date

# Date ranges for past and future appointments
HIST_START   = date(2025, 1, 1)
HIST_END     = date(2025, 12, 31)
FUTURE_START = date(2026, 1, 1)
FUTURE_END   = date(2026, 6, 30)

# Departments open 24 hours
DEPT_24H_NAMES = {"Emergency", "Critical Care"}

# Appointment hours for all other departments
OPENING_HOUR = 7
CLOSING_HOUR = 20

APPOINTMENT_MINUTES = 30
DAILY_CAP = 8   # max appointments per doctor per day
PEDIATRICS_MAX_AGE = 18   # on the appointment date

# Longest stay by room type, in days
ROOM_TYPE_MAX_DAYS = {
    "ICU":       30,
    "General":   14,
    "Private":   14,
    "Treatment":  3,
    "Exam":      None,  # no limit
}

# Departments that use rooms for exam visits
EXAM_DEPTS = {"Radiology", "Laboratory"}

# Shortest stay charged for a room, in days
MIN_ROOM_CHARGE_DAYS = 1

# Notes for records with no medicines
LIFESTYLE_NOTES = [
    "Lifestyle modification advised — no pharmacological treatment at this time",
    "Dietary and exercise changes recommended; no medication prescribed",
    "Watchful waiting — follow up in 4 weeks if symptoms persist",
    "Patient counselled on sleep hygiene and stress reduction; no Rx required",
]

# Rule tested by each check in the notebooks
RULES = {
    "V03": "Appointment department matches the doctor's department",
    "V04": "Medical records match completed visits",
    "V05": "Bills match appointment status",
    "V06": "Payment details agree with payment status",
    "V07": "Bill totals equal their line items",
    "V08": "Rooms fit the visit they are assigned to",
    "V09": "No room holds two stays at once",
    "V10": "Appointments fall inside the doctor's schedule",
    "V11": "Closed stays are within the limit for the room type",
    "V12": "Every department is active in every month of 2025",
    "V13": "No appointment is dated before the patient was born",
    "V14": "A patient is in only one room at a time",
    "V15": "No scheduled visit is marked as paid",
    "V16": "No open stay is longer than the room type allows",
    "V17": "IDs are unique and links resolve across all 14 files",
    "V18": "Generated files are identical to the published dataset",
    "V20": "Medication is charged exactly when a medicine was prescribed",
    "V21": "Rooms are charged once per stay and never for Radiology or Laboratory",
}

# Number of bad rows expected from each documented fault
KNOWN_FAULTS = {"V12": 9, "V13": 52, "V14": 226, "V16": 5}

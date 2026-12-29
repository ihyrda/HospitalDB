# HospitalDB

## Overview

HospitalDB is a synthetic hospital database that was generated and checked in Python, loaded into SQL Server, and analyzed in T-SQL. It contains 14 tables covering 18,000 completed visits across nine departments in 2025. **No patient, doctor or visit in it is real.**

The project began as a database analytics course project (April 2026), with 11 tables and 700 completed visits. It was later rebuilt with doctor schedules, staff shifts, itemized bills and a larger set of validation checks, supporting additional business questions, such as how a doctor's workload compares with their scheduled hours. The results reflect the rules used to generate the data and do not describe real hospitals.

**Tools:** Python (pandas, Faker), Jupyter, SQL Server, T-SQL

## Database design

The design is normalized around the appointment. Medical records, bills and room assignments depend on the appointment rather than storing patient and doctor details directly, because the patient and doctor are already identified by the appointment. This reduces redundancy and keeps the tables consistent with each other.

```mermaid
erDiagram
    DEPARTMENT ||--o{ DOCTOR : employs
    DEPARTMENT ||--o{ STAFF : employs
    DEPARTMENT ||--o{ ROOM : has
    DEPARTMENT ||--o{ APPOINTMENT : serves
    DOCTOR ||--o{ DOCTOR_SCHEDULE : works
    STAFF ||--o{ STAFF_SHIFT : works
    PATIENT ||--o{ APPOINTMENT : books
    DOCTOR ||--o{ APPOINTMENT : sees
    APPOINTMENT ||--o| MEDICAL_RECORD : has
    MEDICAL_RECORD ||--o{ PRESCRIPTION : lists
    MEDICINE ||--o{ PRESCRIPTION : "is prescribed in"
    APPOINTMENT ||--o| ROOM_ASSIGNMENT : uses
    ROOM ||--o{ ROOM_ASSIGNMENT : hosts
    APPOINTMENT ||--o| BILLING : has
    BILLING ||--o{ BILLING_LINE_ITEM : contains
```

*Figure 1: Simplified diagram of the 14 tables. The [full diagram](docs/ERD.md) has every column, type and key.*

A medical record may contain several prescriptions, and a bill is made up of one or more line items. The medical record also keeps a free-text prescription note, similar to what a doctor would write. This field is not linked to the prescription table by a key, but it was used to generate the prescription rows.

Three [views](sql/views.sql) join the tables for dashboards and reports. They cover appointments, individual charges and each doctor's weekly hours.

## Generating the data

The data was generated one table at a time, so that each table could be built from the ones before it. Departments, medicines and rooms used controlled values rather than fully random generation. Patients, doctors and staff were given made-up personal details, and each doctor's specialization was matched to their department.

Because appointments drive much of the rest of the database, they follow the most rules. Each department was given a monthly target with seasonal adjustments, and each visit had to be in the doctor's department and start within that doctor's weekly schedule. Neither a doctor nor a patient could have two visits with the same start time, and doctors were limited to eight visits a day. The course version had only a basic availability status for doctors, as detailed schedules would have added significant complexity to generating appointments.

Medical records were then created for completed visits only. The diagnosis, treatment plan and medicines were chosen from lists for each department, and the prescription rows were generated from the notes in those records. Rooms were assigned to completed visits within the same department, with admission and discharge times. Bills were itemized from the care at each visit, starting with a consultation and adding any imaging, lab work, procedures, medication or room charges. Cancelled visits have no bill, and visits scheduled for 2026 only have a pending consultation charge.

Several patterns were also set on purpose, including a higher unpaid rate in Neurology, more Orthopedics cancellations in January and February, an uneven share of visits between the Cardiology doctors, and higher Critical Care procedure charges in the colder months.

Overall, the process combined randomization with rule-based controls. It uses a fixed seed (42) and a fixed reference date (June 4, 2026), so a full run recreates the published files exactly. The notebooks are listed in [S1](#s1-data-generation-notebooks).

## Business rules and checks

The database enforces the core structure through keys, links between tables, allowed values, and one visit per start time for each doctor and patient. Most operational rules were enforced while the data was generated instead. Some were left out of the database because real hospital operations may need flexibility, such as the rule that a visit is in the doctor's department. Others compare rows across tables, which an ordinary constraint cannot do. This distinction is important, because the database will accept data that breaks those rules. They have to be checked separately.

There are 21 numbered checks. Each one runs as soon as the tables it needs exist, so that a problem is caught before other tables are built on it, and three of them run after the data is loaded into SQL Server. In the final data, 17 checks pass and four find known faults, which are counted and documented rather than hidden. If a check finds any other number of bad rows, the run stops. The rules and checks are listed in [S2](#s2-business-rules-and-dataset-checks) and the known faults in [S3](#s3-known-faults). The results are saved for both the [generated files](data/check_results.csv) and the [loaded database](sql_results/validation_results.md).

### How one billing rule changed the results

Rooms were planned for inpatient visits and are charged by the day, with a minimum of one day. During the rebuild, nearly all Radiology and Laboratory visits were given an exam room for 30 to 90 minutes, and each exam was charged for a full day. One 30-minute lab visit was billed $1,970.57, including $1,237.00 for the room. No check covered this at the time, so a rule was added that the price of the test includes the room, along with a check that tests it.

*Table 1: Billing for completed visits before and after the rule was added.*

| Completed visits | Before | After |
|---|---:|---:|
| Radiology's rank by amount billed | 2nd | 6th |
| Laboratory's rank by amount billed | 3rd | 8th |
| Total billed | $40,997,045 | $33,536,514 |
| Emergency's share of the total | 31.1% | 38.0% |

This is a choice made for a fictional hospital, and real hospitals may bill differently. The data from before the change is not in this repository.

## Business questions

Eight [business questions](sql/business_questions.sql) were used to show what the database can support. The [results](sql_results/business_questions_results.rpt) come from a clean rebuild of the database from the CSV files, and billing figures count completed visits only. Three questions are discussed below and four are summarized in Table 2. The last, on ICU occupancy, is covered under the limitations.

**Unpaid bills.** In Neurology, 36.0% of bills are unpaid, compared with 13.5% across the other departments (Figure 2). By amount, 56.6% of what Neurology billed is still outstanding (unpaid or pending), compared with 23.9% for the hospital as a whole. This supports reviewing Neurology first when following up on unpaid bills. However, Neurology holds only 11.6% of the hospital's outstanding balance, while Emergency bills far more and holds 34.0%, so improving Neurology alone would have a limited effect on the total. The records do not include why a bill is outstanding, so the cause cannot be determined.

![Bar chart of unpaid bills by department. Neurology is at 36.0%, the others between 12.7% and 14.6%.](docs/charts/collections_by_department.png)

*Figure 2: Share of bills unpaid by department, completed visits only.*

**Doctor workload.** In Cardiology, doctor 100 has the most visits, with 681. When compared by scheduled hours, doctor 100 is about level with doctor 98, who has 155 fewer visits but works 12 fewer hours a week (Figure 3). Visit counts also suggest that doctors 98 and 99 have similar workloads, at 526 and 523 visits, although doctor 99 is scheduled for 60 hours a week and doctor 98 for 36. If visits needed to be reassigned, doctor 99 would have the most availability. Appointments have no recorded length, so this comparison is suited to doctors within one department and not to comparisons between departments.

![Two bar charts for three Cardiology doctors. Doctor 100 leads on visits with 681, and doctor 98 leads slightly on visits per scheduled hour with 0.28.](docs/charts/cardiology_workload.png)

*Figure 3: Cardiology visits by doctor, in total and per scheduled hour.*

**Cancellations.** One in five Orthopedics visits was cancelled in January and 13.2% in February, while the rate stayed close to 7% for the rest of the year (Figure 4). At the usual rate, January would have had about 14 cancellations rather than 38. The increase is limited to one department and two months. One year of data cannot show whether this happens every winter, and the reason for a cancellation is not recorded.

![Bar chart of Orthopedics cancellations by month. January is 20.2%, February 13.2%, and other months between 7.1% and 7.4%.](docs/charts/orthopedics_cancellations.png)

*Figure 4: Orthopedics cancellation rate by month, 2025.*

*Table 2: Summary of the other business questions.*

| Business question | What the query showed | Interpretation / limitation |
|---|---|---|
| Demand by department and month | Emergency had 27.1% of visits. January was the busiest month (1,816 visits) and May the quietest (1,313) | Reflects the monthly targets set for each department |
| Billed and collected | $33.5 million was billed and $25.5 million collected | Useful for comparing departments, but the charges are generated |
| Age of outstanding balances | 74.6% of the outstanding amount is more than 90 days old | Measured from the visit date, as there is no invoice date |
| Critical Care procedure charges | The average charge was about 19% higher from December to February | The increase was set in the generator |

The 15 original course questions are included in the same file, as Q9 to Q23.

## Conclusions and limitations

This project produced a working hospital database that supports recordkeeping and analysis through a normalized SQL Server design, populated with rule-based synthetic data. The queries found the patterns that were set in the data, and the room charge correction showed that data can meet every constraint in the database and still give a misleading result.

Some results need careful interpretation. ICU occupancy depends on six stays that have no discharge time. If those patients are still in their rooms, the ICU was 88% full in December, and if the stays are left out, it was 21% full (Figure 5). Both figures are reported, as the data does not show which is closer to the actual occupancy.

![Line chart of ICU occupancy by month. The two lines match until April, then separate to 88% and 21% in December.](docs/charts/icu_occupancy.png)

*Figure 5: ICU occupancy by month, with the six open stays counted and left out.*

Pediatrics has no completed visits after March. The other departments were booked first and used nearly all the appointments allowed for patients 18 or younger, so Pediatrics should not be compared with other departments over the full year. Rankings of the most frequent patients are also limited, because every patient has between 35 and 40 bookings in 2025. Treatments and medication charges were randomly generated, so they generally do not reflect the diagnosis or the price of the medicine. Giving each diagnosis its own list of medicines would be a good next step.

## Running the project

| Folder | Contents |
|---|---|
| [data/csv/](data/csv/) | The 14 published tables, one file each |
| [pipeline/](pipeline/) | The notebooks that generate and check the data |
| [sql/](sql/) | The schema, loading script, views, validation and business questions |
| [sql_results/](sql_results/) | Saved results of the business questions and the checks after loading |
| [docs/](docs/) | The full diagram and the charts |

**Using the data only:** the CSV files can be opened directly. An empty field means NULL.

**Loading the database:** this requires Windows, Python 3.13, SQL Server Express and ODBC Driver 17. From the repository root:

```
py -3.13 -m pip install -r requirements.txt
py -3.13 sql/load_from_csv.py HospitalDB
py -3.13 sql/run_validation.py HospitalDB
```

The SQL scripts expect the name `HospitalDB`, and the loader stops if that database already exists. Add `--server <name>` if the server is not `localhost\SQLEXPRESS`. The business questions can then be opened and run in SSMS.

**Generating the data again:** SQL Server is not needed, and a full run takes about 2 minutes once the packages above are installed.

```
py -3.13 pipeline/run_pipeline.py 0
```

The number is the notebook to start from, so `6` runs notebooks 06 to 10. This only works once the files from the earlier notebooks are in `pipeline/output/csv/`, so a fresh copy has to start from 0. A run replaces the saved notebook outputs, and it stops at the first notebook with an error or a failed check.

## Data source and licence

Patients, doctors and staff were generated with Faker. Medicine names, manufacturers and prices come from the Ontario Drug Benefit formulary, with two exceptions: the ferrous sulfate entry was written by hand, and the price of cyclobenzaprine was randomly generated because the formulary has none. Details are in the [source notes](pipeline/reference_data/SOURCE.md).

Contains information licensed under the [Open Government Licence – Ontario](https://data.ontario.ca/dataset/ontario-drug-benefit-formulary-comparative-drug-index-formularycdi). The code is under the [MIT License](LICENSE), and the formulary data is under its own licence, as noted above.

## Supplemental

### S1: Data generation notebooks

The eleven notebooks run in order and do not use a database. They share one file for the hospital's rules, check names and known fault counts, and another for reading and saving the tables and recording the check results.

<details>
<summary>Show the notebooks and the rows each one generates</summary>

| Notebook | What it generates | Rows generated |
|---|---|---|
| `00_formulary_prep` | Formulary CSV files (reference files only) | 8,553 formulary rows; 1,390 candidates |
| `01_reference_tables` | Departments and medicines | Department 9; Medicine 58 |
| `02_patients` | Patients | Patient 525 |
| `03_doctors_staff` | Doctors, staff and their weekly schedules | Doctor 35; Doctor_Schedule 154; Staff 54; Staff_Shift 257 |
| `04_rooms` | Rooms | Room 67 |
| `05_appointments` | Appointments | Appointment 20,164 |
| `06_medical_records` | A record for each completed appointment | Medical_Record 18,001 |
| `07_room_assignments` | Room stays and room use | Room_Assignment 8,230 |
| `08_billing` | Bills and their line items | Billing 18,701; Billing_Line_Item 49,313 |
| `09_prescriptions` | Prescriptions parsed from medical records | Prescription 32,932 |
| `10_validation` | Final checks on all 14 files | V17 and V18 pass |

</details>

### S2: Business rules and dataset checks

The business rules test whether the data follows how the hospital works. "Enforced by" is what prevents a bad row, which is the database, the notebook that generates the data, or nothing. "Tested in 05" is a test in notebook 05 that has no number.

<details>
<summary>Show the 20 business rules</summary>

| Rule | Enforced by | Check | Result |
|---|---|---|---|
| A visit has at most one bill, one medical record and one room | Database | V02 | Pass |
| A doctor or patient has one visit per start time | Database | V02 | Pass |
| A visit is in the doctor's department | Notebook 05 | V03 | Pass |
| A visit starts inside the doctor's schedule | Notebook 05 | V10 | Pass |
| A doctor has at most 8 visits a day | Notebook 05 | Tested in 05 | Pass |
| Pediatrics patients are 18 or younger on the day | Notebook 05 | Tested in 05 | Pass |
| Only Emergency and Critical Care have visits outside 07:00 to 19:59 | Notebook 05 | Tested in 05 | Pass |
| Completed visits, and only those, have a medical record | Notebook 06 | V04 | Pass |
| Rooms go to completed visits in the same department | Notebook 07 | V08 | Pass |
| A room holds one stay at a time | Notebook 07 | V09 | Pass |
| A closed stay is within the limit for the room type | Notebook 07 | V11 | Pass |
| Cancelled visits have no bill, and scheduled visits have a consultation only | Notebook 08 | V05 | Pass |
| Only paid bills have a payment date and method | Notebook 08 | V06 | Pass |
| A bill's total is the sum of its lines | Notebook 08 | V07 | Pass |
| Medication is charged only when a medicine was prescribed | Notebook 08 | V20 | Pass |
| Radiology and Laboratory visits have no separate room charge | Notebook 08 | V21 | Pass, after the fix |
| A scheduled visit is not marked as paid | Notebook 08 | V15 | Pass, after the fix |
| A visit is not before the patient was born | Nothing | V13 | 52 known faults, for 4 patients |
| A patient is in only one room at a time | Nothing | V14 | 226 known faults |
| An open stay is within the limit for the room type | Nothing | V16 | 5 known faults |

The scheduled visits fix changed the bills for all 700 scheduled visits to Pending, because 521 had been marked as paid before the visit happened.

</details>

The dataset checks test whether the data is complete, linked up and loaded correctly. V02 is in both tables, as it confirms that the database constraints behind the first two business rules are active.

<details>
<summary>Show the six dataset checks</summary>

| Check | What it confirms | Where it runs | Result |
|---|---|---|---|
| V12 | Every department is active in every month of 2025 | Notebook 05 | 9 known faults, all Pediatrics |
| V17 | IDs are unique and links resolve across all 14 files | Notebook 10 | Pass |
| V18 | The generated files match the published ones | Notebook 10 | Pass |
| V01 | Every table has the expected number of rows | After loading | Pass |
| V02 | The database constraints are active | After loading | Pass |
| V19 | The views agree with their tables | After loading | Pass |

</details>

### S3: Known faults

| Check | Rows | What the check finds |
|---|---:|---|
| V12 | 9 | Pediatrics has 215 completed visits from January to March and none in the other nine months of 2025. The other departments had used 2,490 of the 2,720 appointments allowed for the 68 patients that Pediatrics could book |
| V13 | 52 | Visits dated before the patient was born, for 4 patients |
| V14 | 226 | Pairs of overlapping room stays, for 165 patients. A stay with no discharge time counts as still going, and 24 of the pairs depend on this |
| V16 | 5 | Open ICU stays over the 30-day limit. The sixth open stay began on December 19, so it was still within the limit at the end of the year |

In addition, 124 completed visits from the last week of 2025 have payment dates in January 2026. This is not counted as a fault, as payments are dated up to seven days after the visit.

# Entity relationship diagram

All 14 tables, with their columns, types and keys. It matches the [schema](../sql/schema.sql). The [main README](../README.md#database-design) has a simpler version.

| Symbol | Meaning |
|---|---|
| PK | Primary key |
| FK | Foreign key |
| UK | Unique: no two rows share a value |
| Line ending in two bars | Exactly one |
| Line ending in a circle and a bar | None or one: a visit has at most one bill |
| Line ending in a circle and a fork | Any number: a department has many doctors |

```mermaid
erDiagram
    DEPARTMENT {
        int DepartmentID PK
        varchar DepartmentName
        varchar Location
        varchar PhoneExtension UK
    }

    PATIENT {
        int PatientID PK
        varchar FirstName
        varchar LastName
        date DateOfBirth
        varchar Gender
        varchar Address
        varchar PhoneNumber UK
        varchar Email UK
        varchar EmergencyContactName
        varchar EmergencyContactPhone
    }

    MEDICINE {
        int MedicineID PK
        varchar MedicineName
        varchar Manufacturer
        int StockQuantity
        decimal Price
    }

    DOCTOR {
        int DoctorID PK
        varchar FirstName
        varchar LastName
        varchar Specialization
        varchar PhoneNumber UK
        varchar Email UK
        int DepartmentID FK
    }

    DOCTOR_SCHEDULE {
        int ScheduleID PK
        int DoctorID FK
        varchar DayOfWeek
        time StartTime
        time EndTime
        bit IsActive
    }

    ROOM {
        int RoomID PK
        varchar RoomNumber UK
        int DepartmentID FK
        varchar RoomType
        int Capacity
    }

    APPOINTMENT {
        int AppointmentID PK
        int PatientID FK
        int DoctorID FK
        int DepartmentID FK
        date AppointmentDate
        time AppointmentTime
        varchar Status
    }

    MEDICAL_RECORD {
        int RecordID PK
        int AppointmentID FK, UK
        date VisitDate
        varchar Diagnosis
        varchar TreatmentPlan
        varchar Prescription
    }

    PRESCRIPTION {
        int PrescriptionID PK
        int RecordID FK
        int MedicineID FK
        varchar Dosage
        varchar Frequency
        varchar Duration
    }

    BILLING {
        int BillingID PK
        int AppointmentID FK, UK
        decimal TotalAmount
        varchar PaymentStatus
        date PaymentDate
        varchar PaymentMethod
    }

    BILLING_LINE_ITEM {
        int LineItemID PK
        int BillingID FK
        varchar ServiceType
        varchar Description
        decimal Amount
    }

    ROOM_ASSIGNMENT {
        int AssignmentID PK
        int RoomID FK
        int AppointmentID FK, UK
        datetime AdmissionDatetime
        datetime DischargeDatetime
    }

    STAFF {
        int StaffID PK
        varchar FirstName
        varchar LastName
        varchar Role
        int DepartmentID FK
        varchar PhoneNumber UK
        varchar Email UK
    }

    STAFF_SHIFT {
        int ShiftID PK
        int StaffID FK
        varchar DayOfWeek
        time StartTime
        time EndTime
        varchar ShiftType
    }

    DEPARTMENT ||--o{ DOCTOR : employs
    DEPARTMENT ||--o{ ROOM : has
    DEPARTMENT ||--o{ APPOINTMENT : serves
    DOCTOR ||--o{ DOCTOR_SCHEDULE : works
    PATIENT ||--o{ APPOINTMENT : books
    DOCTOR ||--o{ APPOINTMENT : sees
    APPOINTMENT ||--o| MEDICAL_RECORD : has
    MEDICAL_RECORD ||--o{ PRESCRIPTION : lists
    MEDICINE ||--o{ PRESCRIPTION : "is prescribed in"
    APPOINTMENT ||--o| ROOM_ASSIGNMENT : uses
    ROOM ||--o{ ROOM_ASSIGNMENT : hosts
    APPOINTMENT ||--o| BILLING : has
    BILLING ||--o{ BILLING_LINE_ITEM : contains
    DEPARTMENT ||--o{ STAFF : employs
    STAFF ||--o{ STAFF_SHIFT : works
```

The diagram can't show two constraints on appointments. A doctor can't have two visits with the same date and start time, and neither can a patient.

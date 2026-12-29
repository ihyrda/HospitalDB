-- Hospital database schema for SQL Server: 14 tables, parent tables first.
-- sql/load_from_csv.py runs this file. Run it in SSMS to create an empty database.

CREATE DATABASE HospitalDB;
GO
USE HospitalDB;
GO


-- 1. Tables with no foreign keys

CREATE TABLE Department (
    DepartmentID   INT           IDENTITY(1,1) PRIMARY KEY,
    DepartmentName VARCHAR(100)  NOT NULL,
    Location       VARCHAR(100)  NOT NULL,
    PhoneExtension VARCHAR(20)   NOT NULL UNIQUE
);

CREATE TABLE Patient (
    PatientID             INT          IDENTITY(1,1) PRIMARY KEY,
    FirstName             VARCHAR(50)  NOT NULL,
    LastName              VARCHAR(50)  NOT NULL,
    DateOfBirth           DATE         NOT NULL,
    Gender                VARCHAR(20)  NOT NULL,
    Address               VARCHAR(255) NOT NULL,
    PhoneNumber           VARCHAR(20)  NOT NULL UNIQUE,
    Email                 VARCHAR(100) UNIQUE,
    EmergencyContactName  VARCHAR(100) NOT NULL,
    EmergencyContactPhone VARCHAR(20)  NOT NULL,
    CONSTRAINT CK_Patient_DateOfBirth
        CHECK (DateOfBirth < CAST(GETDATE() AS DATE)),
    CONSTRAINT CK_Patient_Gender
        CHECK (Gender IN ('Male', 'Female'))
);

CREATE TABLE Medicine (
    MedicineID    INT            IDENTITY(1,1) PRIMARY KEY,
    MedicineName  VARCHAR(100)   NOT NULL,
    Manufacturer  VARCHAR(100)   NOT NULL,
    StockQuantity INT            NOT NULL,
    Price         DECIMAL(10,2)  NOT NULL,
    CONSTRAINT CK_Medicine_StockQuantity CHECK (StockQuantity >= 0),
    CONSTRAINT CK_Medicine_Price         CHECK (Price >= 0)
);


-- 2. Doctors, staff and rooms

CREATE TABLE Doctor (
    DoctorID       INT          IDENTITY(1,1) PRIMARY KEY,
    FirstName      VARCHAR(50)  NOT NULL,
    LastName       VARCHAR(50)  NOT NULL,
    Specialization VARCHAR(100) NOT NULL,
    PhoneNumber    VARCHAR(20)  NOT NULL UNIQUE,
    Email          VARCHAR(100) NOT NULL UNIQUE,
    DepartmentID   INT          NOT NULL,
    CONSTRAINT FK_Doctor_Department
        FOREIGN KEY (DepartmentID) REFERENCES Department(DepartmentID)
);

-- One row per working block. A shift that crosses midnight is stored as two rows.
CREATE TABLE Doctor_Schedule (
    ScheduleID   INT         IDENTITY(1,1) PRIMARY KEY,
    DoctorID     INT         NOT NULL,
    DayOfWeek    VARCHAR(10) NOT NULL,
    StartTime    TIME        NOT NULL,
    EndTime      TIME        NOT NULL,
    IsActive     BIT         NOT NULL DEFAULT 1,
    CONSTRAINT FK_DoctorSchedule_Doctor
        FOREIGN KEY (DoctorID) REFERENCES Doctor(DoctorID),
    CONSTRAINT CK_DoctorSchedule_DayOfWeek
        CHECK (DayOfWeek IN ('Monday','Tuesday','Wednesday',
                             'Thursday','Friday','Saturday','Sunday')),
    CONSTRAINT CK_DoctorSchedule_TimeOrder
        CHECK (EndTime > StartTime)
);

CREATE TABLE Staff (
    StaffID     INT          IDENTITY(1,1) PRIMARY KEY,
    FirstName   VARCHAR(50)  NOT NULL,
    LastName    VARCHAR(50)  NOT NULL,
    Role        VARCHAR(50)  NOT NULL,
    DepartmentID INT         NOT NULL,
    PhoneNumber VARCHAR(20)  NOT NULL UNIQUE,
    Email       VARCHAR(100) NOT NULL UNIQUE,
    CONSTRAINT FK_Staff_Department
        FOREIGN KEY (DepartmentID) REFERENCES Department(DepartmentID)
);

-- One row per shift. A shift that crosses midnight is stored as two rows.
CREATE TABLE Staff_Shift (
    ShiftID    INT         IDENTITY(1,1) PRIMARY KEY,
    StaffID    INT         NOT NULL,
    DayOfWeek  VARCHAR(10) NOT NULL,
    StartTime  TIME        NOT NULL,
    EndTime    TIME        NOT NULL,
    ShiftType  VARCHAR(20) NOT NULL,
    CONSTRAINT FK_StaffShift_Staff
        FOREIGN KEY (StaffID) REFERENCES Staff(StaffID),
    CONSTRAINT CK_StaffShift_DayOfWeek
        CHECK (DayOfWeek IN ('Monday','Tuesday','Wednesday',
                             'Thursday','Friday','Saturday','Sunday')),
    CONSTRAINT CK_StaffShift_TimeOrder
        CHECK (EndTime > StartTime),
    CONSTRAINT CK_StaffShift_ShiftType
        CHECK (ShiftType IN ('Morning','Evening','Night'))
);

-- Whether a room is occupied is worked out from Room_Assignment.
CREATE TABLE Room (
    RoomID       INT          IDENTITY(1,1) PRIMARY KEY,
    RoomNumber   VARCHAR(20)  NOT NULL UNIQUE,
    DepartmentID INT          NOT NULL,
    RoomType     VARCHAR(50)  NOT NULL,
    Capacity     INT          NOT NULL DEFAULT 1,
    CONSTRAINT FK_Room_Department
        FOREIGN KEY (DepartmentID) REFERENCES Department(DepartmentID),
    CONSTRAINT CK_Room_RoomType
        CHECK (RoomType IN ('General','Private','ICU','Treatment','Exam')),
    CONSTRAINT CK_Room_Capacity
        CHECK (Capacity >= 1)
);


-- 3. Appointments

CREATE TABLE Appointment (
    AppointmentID   INT          IDENTITY(1,1) PRIMARY KEY,
    PatientID       INT          NOT NULL,
    DoctorID        INT          NOT NULL,
    DepartmentID    INT          NOT NULL,
    AppointmentDate DATE         NOT NULL,
    AppointmentTime TIME         NOT NULL,
    Status          VARCHAR(20)  NOT NULL,
    CONSTRAINT FK_Appointment_Patient
        FOREIGN KEY (PatientID)     REFERENCES Patient(PatientID),
    CONSTRAINT FK_Appointment_Doctor
        FOREIGN KEY (DoctorID)      REFERENCES Doctor(DoctorID),
    CONSTRAINT FK_Appointment_Department
        FOREIGN KEY (DepartmentID)  REFERENCES Department(DepartmentID),
    CONSTRAINT CK_Appointment_Status
        CHECK (Status IN ('Scheduled','Completed','Cancelled')),
    -- Prevents double-booking the same doctor or patient in the same slot
    CONSTRAINT UQ_Appointment_DoctorSlot
        UNIQUE (DoctorID, AppointmentDate, AppointmentTime),
    CONSTRAINT UQ_Appointment_PatientSlot
        UNIQUE (PatientID, AppointmentDate, AppointmentTime)
);


-- 4. Medical records, bills and room stays

-- At most one record per appointment.
CREATE TABLE Medical_Record (
    RecordID      INT           IDENTITY(1,1) PRIMARY KEY,
    AppointmentID INT           NOT NULL UNIQUE,
    VisitDate     DATE          NOT NULL,
    Diagnosis     VARCHAR(255)  NOT NULL,
    TreatmentPlan VARCHAR(500),
    Prescription  VARCHAR(500),  -- The doctor's note, as free text
    CONSTRAINT FK_MedicalRecord_Appointment
        FOREIGN KEY (AppointmentID) REFERENCES Appointment(AppointmentID)
);

-- At most one bill per appointment. TotalAmount is stored, and is the sum of the bill's line items.
CREATE TABLE Billing (
    BillingID     INT            IDENTITY(1,1) PRIMARY KEY,
    AppointmentID INT            NOT NULL UNIQUE,
    TotalAmount   DECIMAL(10,2)  NOT NULL,
    PaymentStatus VARCHAR(20)    NOT NULL,
    PaymentDate   DATE           NULL,
    PaymentMethod VARCHAR(50)    NULL,
    CONSTRAINT FK_Billing_Appointment
        FOREIGN KEY (AppointmentID) REFERENCES Appointment(AppointmentID),
    CONSTRAINT CK_Billing_TotalAmount
        CHECK (TotalAmount >= 0),
    CONSTRAINT CK_Billing_PaymentStatus
        CHECK (PaymentStatus IN ('Paid','Unpaid','Pending')),
    CONSTRAINT CK_Billing_PaymentMethod
        CHECK (PaymentMethod IS NULL
               OR PaymentMethod IN ('Cash','Credit Card','Debit Card',
                                    'Insurance','Online'))
);

-- One row per charge on a bill.
CREATE TABLE Billing_Line_Item (
    LineItemID    INT            IDENTITY(1,1) PRIMARY KEY,
    BillingID     INT            NOT NULL,
    ServiceType   VARCHAR(50)    NOT NULL,
    Description   VARCHAR(255)   NULL,
    Amount        DECIMAL(10,2)  NOT NULL,
    CONSTRAINT FK_BillingLineItem_Billing
        FOREIGN KEY (BillingID) REFERENCES Billing(BillingID),
    CONSTRAINT CK_BillingLineItem_ServiceType
        CHECK (ServiceType IN ('Consultation','Lab','Imaging',
                               'Room','Procedure','Medication','Other')),
    CONSTRAINT CK_BillingLineItem_Amount
        CHECK (Amount >= 0)
);

-- At most one room per appointment. A stay with no DischargeDatetime is still open.
CREATE TABLE Room_Assignment (
    AssignmentID      INT       IDENTITY(1,1) PRIMARY KEY,
    RoomID            INT       NOT NULL,
    AppointmentID     INT       NOT NULL UNIQUE,
    AdmissionDatetime DATETIME  NOT NULL,
    DischargeDatetime DATETIME  NULL,
    CONSTRAINT FK_RoomAssignment_Room
        FOREIGN KEY (RoomID)        REFERENCES Room(RoomID),
    CONSTRAINT FK_RoomAssignment_Appointment
        FOREIGN KEY (AppointmentID) REFERENCES Appointment(AppointmentID),
    CONSTRAINT CK_RoomAssignment_DateOrder
        CHECK (DischargeDatetime IS NULL
               OR DischargeDatetime > AdmissionDatetime)
);


-- 5. Prescriptions

-- One row per medicine prescribed on a medical record.
CREATE TABLE Prescription (
    PrescriptionID INT          IDENTITY(1,1) PRIMARY KEY,
    RecordID       INT          NOT NULL,
    MedicineID     INT          NOT NULL,
    Dosage         VARCHAR(50)  NOT NULL,
    Frequency      VARCHAR(50)  NOT NULL,
    Duration       VARCHAR(50)  NOT NULL,
    CONSTRAINT FK_Prescription_MedicalRecord
        FOREIGN KEY (RecordID)   REFERENCES Medical_Record(RecordID),
    CONSTRAINT FK_Prescription_Medicine
        FOREIGN KEY (MedicineID) REFERENCES Medicine(MedicineID)
);


-- 6. Roles and users (optional, commented out)

-- Admin login (SQL authentication). Set a password before use.
-- CREATE LOGIN HospitalAdmin WITH PASSWORD = '<SET_A_STRONG_PASSWORD>';
-- CREATE USER  HospitalAdmin FOR LOGIN HospitalAdmin;
-- ALTER ROLE db_owner ADD MEMBER HospitalAdmin;

-- Read-only role for reporting users
-- CREATE ROLE HospitalReadOnly;
-- GRANT SELECT ON SCHEMA::dbo TO HospitalReadOnly;

-- Example read-only user
-- CREATE LOGIN HospitalUser1 WITH PASSWORD = '<SET_A_STRONG_PASSWORD>';
-- CREATE USER  HospitalUser1 FOR LOGIN HospitalUser1;
-- ALTER ROLE HospitalReadOnly ADD MEMBER HospitalUser1;

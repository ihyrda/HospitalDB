-- Three views for reporting, followed by queries that check them.
-- sql/load_from_csv.py runs this file after loading the tables.

USE HospitalDB;
GO

-- One row per appointment, with its patient, doctor, department, bill, record and room

CREATE OR ALTER VIEW v_AppointmentFact AS
SELECT
    -- Keys
    a.AppointmentID,
    a.PatientID,
    a.DoctorID,
    a.DepartmentID,

    -- Appointment fields
    a.AppointmentDate,
    a.AppointmentTime,
    a.Status,

    -- Date fields
    YEAR(a.AppointmentDate)                                     AS AppointmentYear,
    MONTH(a.AppointmentDate)                                    AS AppointmentMonth,
    DATENAME(MONTH, a.AppointmentDate)                          AS AppointmentMonthName,
    DATEPART(QUARTER, a.AppointmentDate)                        AS AppointmentQuarter,
    DATEPART(WEEK, a.AppointmentDate)                           AS AppointmentWeek,
    DATENAME(WEEKDAY, a.AppointmentDate)                        AS AppointmentDayName,
    DATEPART(WEEKDAY, a.AppointmentDate)                        AS AppointmentDayOfWeek,
    CASE WHEN DATEPART(WEEKDAY, a.AppointmentDate) IN (1,7)
         THEN 1 ELSE 0 END                                      AS IsWeekend,
    CASE WHEN a.AppointmentDate <= '2025-12-31'
         THEN 'Historical' ELSE 'Scheduled' END                 AS DataWindow,

    -- Season
    CASE
        WHEN MONTH(a.AppointmentDate) IN (12, 1, 2)  THEN 'Winter'
        WHEN MONTH(a.AppointmentDate) IN (3, 4, 5)   THEN 'Spring'
        WHEN MONTH(a.AppointmentDate) IN (6, 7, 8)   THEN 'Summer'
        ELSE 'Fall'
    END                                                         AS Season,

    -- Year and month, such as 2025-03
    FORMAT(a.AppointmentDate, 'yyyy-MM')                        AS YearMonth,

    -- Time of day
    DATEPART(HOUR, a.AppointmentTime)                           AS AppointmentHour,
    CASE
        WHEN DATEPART(HOUR, a.AppointmentTime) BETWEEN 7  AND 11 THEN 'Morning (07-12)'
        WHEN DATEPART(HOUR, a.AppointmentTime) BETWEEN 12 AND 16 THEN 'Afternoon (12-17)'
        WHEN DATEPART(HOUR, a.AppointmentTime) BETWEEN 17 AND 20 THEN 'Evening (17-21)'
        ELSE 'Night (21-07)'
    END                                                         AS TimeOfDayBucket,

    -- Status flags
    CASE WHEN a.Status = 'Completed'  THEN 1 ELSE 0 END         AS IsCompleted,
    CASE WHEN a.Status = 'Cancelled'  THEN 1 ELSE 0 END         AS IsCancelled,
    CASE WHEN a.Status = 'Scheduled'  THEN 1 ELSE 0 END         AS IsScheduled,

    -- Department fields
    dep.DepartmentName,
    dep.Location                                                AS DepartmentLocation,

    -- Doctor fields
    d.FirstName + ' ' + d.LastName                             AS DoctorName,
    d.Specialization                                            AS DoctorSpecialization,

    -- Patient fields
    p.FirstName + ' ' + p.LastName                             AS PatientName,
    p.Gender                                                    AS PatientGender,
    p.DateOfBirth                                               AS PatientDOB,

    -- Patient age at appointment date
    DATEDIFF(YEAR, p.DateOfBirth, a.AppointmentDate)
        - CASE
            WHEN MONTH(p.DateOfBirth) > MONTH(a.AppointmentDate)
              OR (MONTH(p.DateOfBirth) = MONTH(a.AppointmentDate)
                 AND DAY(p.DateOfBirth) > DAY(a.AppointmentDate))
            THEN 1 ELSE 0
          END                                                   AS PatientAgeAtAppointment,

    -- Patient age band at appointment date
    CASE
        WHEN DATEDIFF(YEAR, p.DateOfBirth, a.AppointmentDate)
             - CASE
                 WHEN MONTH(p.DateOfBirth) > MONTH(a.AppointmentDate)
                   OR (MONTH(p.DateOfBirth) = MONTH(a.AppointmentDate)
                      AND DAY(p.DateOfBirth) > DAY(a.AppointmentDate))
                 THEN 1 ELSE 0
               END < 18  THEN 'Under 18'
        WHEN DATEDIFF(YEAR, p.DateOfBirth, a.AppointmentDate)
             - CASE
                 WHEN MONTH(p.DateOfBirth) > MONTH(a.AppointmentDate)
                   OR (MONTH(p.DateOfBirth) = MONTH(a.AppointmentDate)
                      AND DAY(p.DateOfBirth) > DAY(a.AppointmentDate))
                 THEN 1 ELSE 0
               END < 40  THEN '18-39'
        WHEN DATEDIFF(YEAR, p.DateOfBirth, a.AppointmentDate)
             - CASE
                 WHEN MONTH(p.DateOfBirth) > MONTH(a.AppointmentDate)
                   OR (MONTH(p.DateOfBirth) = MONTH(a.AppointmentDate)
                      AND DAY(p.DateOfBirth) > DAY(a.AppointmentDate))
                 THEN 1 ELSE 0
               END < 60  THEN '40-59'
        ELSE '60+'
    END                                                         AS PatientAgeBand,

    -- Billing fields (cancelled visits have no bill)
    b.BillingID,
    b.TotalAmount                                               AS BillingTotal,
    b.PaymentStatus,
    b.PaymentMethod,
    b.PaymentDate,
    CASE WHEN b.PaymentStatus = 'Unpaid'  THEN 1 ELSE 0 END    AS IsUnpaid,
    CASE WHEN b.PaymentStatus = 'Pending' THEN 1 ELSE 0 END    AS IsPending,
    CASE WHEN b.PaymentStatus = 'Paid'    THEN 1 ELSE 0 END    AS IsPaid,
    CASE WHEN b.PaymentStatus IN ('Unpaid','Pending')
         THEN b.TotalAmount ELSE 0 END                         AS OutstandingAmount,

    -- Medical record fields (completed visits only)
    mr.RecordID,
    mr.Diagnosis,
    mr.TreatmentPlan,

    -- Room fields (only visits that used a room)
    ra.AssignmentID,
    ra.RoomID,
    r.RoomNumber,
    r.RoomType,
    ra.AdmissionDatetime,
    ra.DischargeDatetime,
    CASE WHEN ra.AssignmentID IS NOT NULL
          AND ra.DischargeDatetime IS NULL THEN 1 ELSE 0 END    AS IsCurrentlyAdmitted,

    -- Length of stay in days (NULL if there is no room or no discharge time)
    CASE
        WHEN ra.DischargeDatetime IS NOT NULL
        THEN ROUND(DATEDIFF(MINUTE, ra.AdmissionDatetime,
                   ra.DischargeDatetime) / 1440.0, 2)
        ELSE NULL
    END                                                         AS LengthOfStayDays,

    -- Length of stay bucket
    CASE
        WHEN ra.AssignmentID IS NULL THEN NULL
        WHEN ra.DischargeDatetime IS NULL THEN 'Still Admitted'
        WHEN DATEDIFF(HOUR, ra.AdmissionDatetime,
             ra.DischargeDatetime) < 4   THEN '< 4 hours'
        WHEN DATEDIFF(HOUR, ra.AdmissionDatetime,
             ra.DischargeDatetime) < 24  THEN '4-24 hours'
        WHEN DATEDIFF(HOUR, ra.AdmissionDatetime,
             ra.DischargeDatetime) < 72  THEN '1-3 days'
        WHEN DATEDIFF(HOUR, ra.AdmissionDatetime,
             ra.DischargeDatetime) < 168 THEN '3-7 days'
        ELSE '7+ days'
    END                                                         AS LOSBucket,

    -- Number of prescriptions
    ISNULL(rx_agg.PrescriptionCount, 0)                        AS PrescriptionCount

FROM Appointment a
JOIN Department  dep ON a.DepartmentID  = dep.DepartmentID
JOIN Doctor      d   ON a.DoctorID      = d.DoctorID
JOIN Patient     p   ON a.PatientID     = p.PatientID
LEFT JOIN Billing          b   ON a.AppointmentID  = b.AppointmentID
LEFT JOIN Medical_Record   mr  ON a.AppointmentID  = mr.AppointmentID
LEFT JOIN Room_Assignment  ra  ON a.AppointmentID  = ra.AppointmentID
LEFT JOIN Room             r   ON ra.RoomID         = r.RoomID
LEFT JOIN (
    SELECT
        p2.RecordID,
        COUNT(p2.PrescriptionID) AS PrescriptionCount
    FROM Prescription p2
    GROUP BY p2.RecordID
) rx_agg ON mr.RecordID = rx_agg.RecordID;
GO


-- One row per doctor, with weekly scheduled hours

CREATE OR ALTER VIEW v_DoctorWeeklySchedule AS
SELECT
    d.DoctorID,
    d.FirstName + ' ' + d.LastName                             AS DoctorName,
    d.Specialization,
    dep.DepartmentID,
    dep.DepartmentName,

    -- Weekly scheduled hours
    ROUND(SUM(daily.DailyMinutes) / 60.0, 1)                   AS WeeklyScheduledHours,

    -- Working days per week
    COUNT(DISTINCT daily.DayOfWeek)                             AS WorkingDaysPerWeek,

    -- 30-minute slots in the weekly hours
    SUM(daily.DailyMinutes) / 30                               AS TheoreticalWeeklySlotsAt30Min,

    -- Days worked, in alphabetical order
    STRING_AGG(daily.DayOfWeek, ', ')
        WITHIN GROUP (ORDER BY daily.DayOfWeek)                AS WorkingDays

FROM Doctor d
JOIN Department dep ON d.DepartmentID = dep.DepartmentID

-- Scheduled minutes per doctor and day
JOIN (
    SELECT
        DoctorID,
        DayOfWeek,
        SUM(DATEDIFF(MINUTE, StartTime, EndTime)) AS DailyMinutes
    FROM Doctor_Schedule
    WHERE IsActive = 1
    GROUP BY DoctorID, DayOfWeek
) daily ON d.DoctorID = daily.DoctorID

GROUP BY
    d.DoctorID,
    d.FirstName,
    d.LastName,
    d.Specialization,
    dep.DepartmentID,
    dep.DepartmentName;
GO


-- One row per billing line item, with its bill, appointment, department and doctor

CREATE OR ALTER VIEW v_BillingLineItemFact AS
SELECT
    bli.LineItemID,
    bli.BillingID,
    bli.ServiceType,
    bli.Description                                             AS LineItemDescription,
    bli.Amount                                                  AS LineItemAmount,

    -- Appointment context
    b.AppointmentID,
    a.AppointmentDate,
    FORMAT(a.AppointmentDate, 'yyyy-MM')                        AS YearMonth,
    MONTH(a.AppointmentDate)                                    AS AppointmentMonth,
    YEAR(a.AppointmentDate)                                     AS AppointmentYear,
    CASE
        WHEN MONTH(a.AppointmentDate) IN (12, 1, 2)  THEN 'Winter'
        WHEN MONTH(a.AppointmentDate) IN (3, 4, 5)   THEN 'Spring'
        WHEN MONTH(a.AppointmentDate) IN (6, 7, 8)   THEN 'Summer'
        ELSE 'Fall'
    END                                                         AS Season,

    -- Department context
    a.DepartmentID,
    dep.DepartmentName,

    -- Doctor context
    a.DoctorID,
    d.FirstName + ' ' + d.LastName                             AS DoctorName,

    -- Billing context
    b.PaymentStatus,
    b.TotalAmount                                               AS BillingTotal,
    CASE WHEN b.PaymentStatus IN ('Unpaid','Pending')
         THEN bli.Amount ELSE 0 END                            AS OutstandingLineAmount

FROM Billing_Line_Item bli
JOIN Billing     b   ON bli.BillingID    = b.BillingID
JOIN Appointment a   ON b.AppointmentID  = a.AppointmentID
JOIN Department  dep ON a.DepartmentID   = dep.DepartmentID
JOIN Doctor      d   ON a.DoctorID       = d.DoctorID;
GO


-- Checks on the three views

-- Row counts
SELECT 'v_AppointmentFact'      AS ViewName, COUNT(*) AS Rows FROM v_AppointmentFact
UNION ALL
SELECT 'v_DoctorWeeklySchedule' AS ViewName, COUNT(*) AS Rows FROM v_DoctorWeeklySchedule
UNION ALL
SELECT 'v_BillingLineItemFact'  AS ViewName, COUNT(*) AS Rows FROM v_BillingLineItemFact;

-- Sample from each view
SELECT TOP 3 * FROM v_AppointmentFact      ORDER BY AppointmentID;
SELECT TOP 3 * FROM v_DoctorWeeklySchedule ORDER BY DoctorID;
SELECT TOP 3 * FROM v_BillingLineItemFact  ORDER BY LineItemID;

-- Share of bills that are unpaid, by department (scheduled visits included)
SELECT
    DepartmentName,
    COUNT(*)                                                    AS TotalBilled,
    SUM(IsUnpaid)                                               AS Unpaid,
    ROUND(SUM(IsUnpaid) * 100.0 / COUNT(*), 1)                 AS UnpaidPct
FROM v_AppointmentFact
WHERE BillingID IS NOT NULL
GROUP BY DepartmentName
ORDER BY UnpaidPct DESC;

-- Doctors with more than 80 scheduled hours a week (should return no rows)
SELECT DoctorName, DepartmentName, WeeklyScheduledHours
FROM v_DoctorWeeklySchedule
WHERE WeeklyScheduledHours > 80
ORDER BY WeeklyScheduledHours DESC;

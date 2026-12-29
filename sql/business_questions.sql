/* business_questions.sql

   Q1 to Q8 are the main business questions. Q9 to Q23 are the questions from the
   course project.

   To run one question in SSMS, select its query and press F5.
   All queries only read data.

   General assumptions for Q1 to Q8:
     - Only completed visits count, unless the question says otherwise.
       Scheduled visits already carry bills and would inflate revenue.
     - Dates are fixed. The data year ends on 2025-12-31.
     - "Billed" is the full bill, "collected" is the paid part, and "outstanding" is
       Unpaid plus Pending. In Q3 to Q5, the Open columns show the outstanding part.

   Q9 to Q12 also count cancelled visits, and Q10 to Q12 also count scheduled ones.
*/

USE HospitalDB;
GO

/* Q1. How does demand vary by department and month? */

-- Q1a. Visits and share by department
SELECT
    dep.DepartmentName,
    COUNT(*) AS CompletedVisits,
    CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS SharePct
FROM Appointment a
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY dep.DepartmentName
ORDER BY CompletedVisits DESC;

-- Q1b. The same visits by month. The last row is the total for all departments.
SELECT
    CASE WHEN GROUPING(dep.DepartmentName) = 1 THEN 'All departments'
         ELSE dep.DepartmentName END AS DepartmentName,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 1  THEN 1 ELSE 0 END) AS Jan,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 2  THEN 1 ELSE 0 END) AS Feb,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 3  THEN 1 ELSE 0 END) AS Mar,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 4  THEN 1 ELSE 0 END) AS Apr,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 5  THEN 1 ELSE 0 END) AS May,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 6  THEN 1 ELSE 0 END) AS Jun,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 7  THEN 1 ELSE 0 END) AS Jul,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 8  THEN 1 ELSE 0 END) AS Aug,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 9  THEN 1 ELSE 0 END) AS Sep,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 10 THEN 1 ELSE 0 END) AS Oct,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 11 THEN 1 ELSE 0 END) AS Nov,
    SUM(CASE WHEN MONTH(a.AppointmentDate) = 12 THEN 1 ELSE 0 END) AS [Dec],
    COUNT(*) AS FullYear
FROM Appointment a
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY ROLLUP (dep.DepartmentName)
ORDER BY GROUPING(dep.DepartmentName), dep.DepartmentName;
GO

/* Q2. Who is busiest for the hours they work?

   NOTE: Visits differ in length, so compare doctors within a department more than
         departments with each other.
   NOTE: In Cardiology, doctor 100 has the most visits but is no busier per hour than
         doctor 98.
   METHOD: Visits and hours are each reduced to one row per doctor before they are
           joined. Joining the raw rows would count the hours once per visit. */

-- Q2a. By department
WITH DoctorVisits AS (
    SELECT DoctorID, COUNT(*) AS Visits
    FROM Appointment
    WHERE Status = 'Completed'
    GROUP BY DoctorID
),
DoctorHours AS (
    SELECT DoctorID, SUM(DATEDIFF(MINUTE, StartTime, EndTime)) / 60.0 AS WeeklyHours
    FROM Doctor_Schedule
    WHERE IsActive = 1
    GROUP BY DoctorID
)
SELECT
    dep.DepartmentName,
    COUNT(*) AS Doctors,
    SUM(ISNULL(v.Visits, 0)) AS Visits,
    CAST(SUM(h.WeeklyHours) AS DECIMAL(6,1)) AS WeeklyHours,
    CAST(SUM(ISNULL(v.Visits, 0)) / (365 / 7.0) / SUM(h.WeeklyHours) AS DECIMAL(5,2)) AS VisitsPerHour
FROM Doctor d
JOIN Department dep ON dep.DepartmentID = d.DepartmentID
JOIN DoctorHours h ON h.DoctorID = d.DoctorID
LEFT JOIN DoctorVisits v ON v.DoctorID = d.DoctorID
GROUP BY dep.DepartmentName
ORDER BY VisitsPerHour DESC;

-- Q2b. By doctor
WITH DoctorVisits AS (
    SELECT DoctorID, COUNT(*) AS Visits
    FROM Appointment
    WHERE Status = 'Completed'
    GROUP BY DoctorID
),
DoctorHours AS (
    SELECT DoctorID, SUM(DATEDIFF(MINUTE, StartTime, EndTime)) / 60.0 AS WeeklyHours
    FROM Doctor_Schedule
    WHERE IsActive = 1
    GROUP BY DoctorID
)
SELECT
    dep.DepartmentName,
    d.DoctorID,
    d.FirstName + ' ' + d.LastName AS DoctorName,
    ISNULL(v.Visits, 0) AS Visits,
    CAST(h.WeeklyHours AS DECIMAL(5,1)) AS WeeklyHours,
    CAST(ISNULL(v.Visits, 0) / (365 / 7.0) / h.WeeklyHours AS DECIMAL(5,2)) AS VisitsPerHour
FROM Doctor d
JOIN Department dep ON dep.DepartmentID = d.DepartmentID
JOIN DoctorHours h ON h.DoctorID = d.DoctorID
LEFT JOIN DoctorVisits v ON v.DoctorID = d.DoctorID
ORDER BY dep.DepartmentName, Visits DESC;
GO

/* Q3. How much of what is billed has been collected? */

SELECT
    CASE WHEN GROUPING(dep.DepartmentName) = 1 THEN 'All departments'
         ELSE dep.DepartmentName END AS DepartmentName,
    SUM(b.TotalAmount) AS Billed,
    SUM(CASE WHEN b.PaymentStatus = 'Paid' THEN b.TotalAmount ELSE 0 END) AS Collected,
    CAST(100.0 * SUM(CASE WHEN b.PaymentStatus <> 'Paid' THEN b.TotalAmount ELSE 0 END)
         / SUM(b.TotalAmount) AS DECIMAL(5,1)) AS OpenPct
FROM Billing b
JOIN Appointment a ON a.AppointmentID = b.AppointmentID
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY ROLLUP (dep.DepartmentName)
ORDER BY GROUPING(dep.DepartmentName), Billed DESC;
GO

/* Q4. Which department has a collections problem?

   NOTE: UnpaidPct counts bills marked Unpaid only. OpenDollarsPct also includes Pending. */

-- Q4a. By department
SELECT
    dep.DepartmentName,
    COUNT(*) AS Bills,
    SUM(CASE WHEN b.PaymentStatus = 'Unpaid' THEN 1 ELSE 0 END) AS UnpaidBills,
    CAST(100.0 * SUM(CASE WHEN b.PaymentStatus = 'Unpaid' THEN 1 ELSE 0 END)
         / COUNT(*) AS DECIMAL(5,1)) AS UnpaidPct,
    CAST(100.0 * SUM(CASE WHEN b.PaymentStatus <> 'Paid' THEN b.TotalAmount ELSE 0 END)
         / SUM(b.TotalAmount) AS DECIMAL(5,1)) AS OpenDollarsPct
FROM Billing b
JOIN Appointment a ON a.AppointmentID = b.AppointmentID
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY dep.DepartmentName
ORDER BY UnpaidPct DESC;

-- Q4b. Neurology against all other departments together
SELECT
    g.DepartmentGroup,
    COUNT(*) AS Bills,
    SUM(CASE WHEN b.PaymentStatus = 'Unpaid' THEN 1 ELSE 0 END) AS UnpaidBills,
    CAST(100.0 * SUM(CASE WHEN b.PaymentStatus = 'Unpaid' THEN 1 ELSE 0 END)
         / COUNT(*) AS DECIMAL(5,1)) AS UnpaidPct
FROM Billing b
JOIN Appointment a ON a.AppointmentID = b.AppointmentID
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
CROSS APPLY (
    SELECT CASE WHEN dep.DepartmentName = 'Neurology' THEN 'Neurology'
                ELSE 'All other departments' END AS DepartmentGroup
) g
WHERE a.Status = 'Completed'
GROUP BY g.DepartmentGroup
ORDER BY UnpaidPct DESC;
GO

/* Q5. How old are the outstanding balances?

   NOTE: Age runs from the visit date to 2025-12-31, because the data has no invoice date. */

WITH OpenBills AS (
    SELECT
        b.TotalAmount,
        DATEDIFF(DAY, a.AppointmentDate, '2025-12-31') AS AgeDays
    FROM Billing b
    JOIN Appointment a ON a.AppointmentID = b.AppointmentID
    WHERE a.Status = 'Completed'
      AND b.PaymentStatus IN ('Unpaid', 'Pending')
),
Aged AS (
    SELECT
        TotalAmount,
        AgeDays,
        CASE WHEN AgeDays <= 30 THEN '0-30'
             WHEN AgeDays <= 90 THEN '31-90'
             ELSE 'Over 90' END AS AgeInDays
    FROM OpenBills
)
SELECT
    AgeInDays,
    COUNT(*) AS Bills,
    SUM(TotalAmount) AS OpenAmount,
    CAST(100.0 * SUM(TotalAmount) / SUM(SUM(TotalAmount)) OVER () AS DECIMAL(5,1)) AS SharePct
FROM Aged
GROUP BY AgeInDays
ORDER BY MIN(AgeDays);
GO

/* Q6. Where do cancellations spike?

   NOTE: CancelledPct is a share of completed and cancelled visits. Scheduled visits are
         left out, since they have not happened yet. */

-- Q6a. The 10 highest department-months
SELECT TOP 10
    dep.DepartmentName,
    MONTH(a.AppointmentDate) AS VisitMonth,
    SUM(CASE WHEN a.Status = 'Cancelled' THEN 1 ELSE 0 END) AS Cancelled,
    COUNT(*) AS CompletedPlusCancelled,
    CAST(100.0 * SUM(CASE WHEN a.Status = 'Cancelled' THEN 1 ELSE 0 END)
         / COUNT(*) AS DECIMAL(5,1)) AS CancelledPct
FROM Appointment a
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status IN ('Completed', 'Cancelled')
GROUP BY dep.DepartmentName, MONTH(a.AppointmentDate)
ORDER BY CancelledPct DESC, dep.DepartmentName, VisitMonth;

-- Q6b. Orthopedics month by month
SELECT
    MONTH(a.AppointmentDate) AS VisitMonth,
    SUM(CASE WHEN a.Status = 'Cancelled' THEN 1 ELSE 0 END) AS Cancelled,
    COUNT(*) AS CompletedPlusCancelled,
    CAST(100.0 * SUM(CASE WHEN a.Status = 'Cancelled' THEN 1 ELSE 0 END)
         / COUNT(*) AS DECIMAL(5,1)) AS CancelledPct
FROM Appointment a
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status IN ('Completed', 'Cancelled')
  AND dep.DepartmentName = 'Orthopedics'
GROUP BY MONTH(a.AppointmentDate)
ORDER BY VisitMonth;
GO

/* Q7. Do Critical Care procedure charges rise in winter?

   NOTE: The average winter charge (December to February) is about 19% higher than in
         the rest of the year. */

-- Q7a. Winter against the rest of the year
SELECT
    s.Season,
    COUNT(*) AS ProcedureCharges,
    CAST(AVG(li.Amount) AS DECIMAL(10,2)) AS AvgCharge
FROM Billing_Line_Item li
JOIN Billing b ON b.BillingID = li.BillingID
JOIN Appointment a ON a.AppointmentID = b.AppointmentID
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
CROSS APPLY (
    SELECT CASE WHEN MONTH(a.AppointmentDate) IN (12, 1, 2) THEN 'Winter (Dec-Feb)'
                ELSE 'Rest of year' END AS Season
) s
WHERE a.Status = 'Completed'
  AND dep.DepartmentName = 'Critical Care'
  AND li.ServiceType = 'Procedure'
GROUP BY s.Season
ORDER BY AvgCharge DESC;

-- Q7b. Month by month
SELECT
    MONTH(a.AppointmentDate) AS VisitMonth,
    COUNT(*) AS ProcedureCharges,
    CAST(AVG(li.Amount) AS DECIMAL(10,2)) AS AvgCharge
FROM Billing_Line_Item li
JOIN Billing b ON b.BillingID = li.BillingID
JOIN Appointment a ON a.AppointmentID = b.AppointmentID
JOIN Department dep ON dep.DepartmentID = a.DepartmentID
WHERE a.Status = 'Completed'
  AND dep.DepartmentName = 'Critical Care'
  AND li.ServiceType = 'Procedure'
GROUP BY MONTH(a.AppointmentDate)
ORDER BY VisitMonth;
GO

/* Q8. How full are the ICU rooms over time?

   NOTE: An open stay has no discharge time. OpenStaysCountedPct counts open stays as
         lasting to the end of the year. OpenStaysLeftOutPct leaves them out.
   METHOD: Each stay is trimmed to the month, so one that crosses into the next month
           is split between them. */

WITH Months AS (
    SELECT MonthStart, MonthEnd
    FROM (VALUES
        (CAST('2025-01-01' AS DATETIME2(0)), CAST('2025-02-01' AS DATETIME2(0))),
        ('2025-02-01', '2025-03-01'),
        ('2025-03-01', '2025-04-01'),
        ('2025-04-01', '2025-05-01'),
        ('2025-05-01', '2025-06-01'),
        ('2025-06-01', '2025-07-01'),
        ('2025-07-01', '2025-08-01'),
        ('2025-08-01', '2025-09-01'),
        ('2025-09-01', '2025-10-01'),
        ('2025-10-01', '2025-11-01'),
        ('2025-11-01', '2025-12-01'),
        ('2025-12-01', '2026-01-01')
    ) AS m(MonthStart, MonthEnd)
),
IcuStays AS (
    SELECT
        CAST(ra.AdmissionDatetime AS DATETIME2(0)) AS StayStart,
        CAST(ISNULL(ra.DischargeDatetime, '2026-01-01') AS DATETIME2(0)) AS StayEnd,
        CASE WHEN ra.DischargeDatetime IS NULL THEN 1 ELSE 0 END AS IsOpen
    FROM Room_Assignment ra
    JOIN Room r ON r.RoomID = ra.RoomID
    WHERE r.RoomType = 'ICU'
),
Trimmed AS (
    -- The part of each stay that falls inside each month
    SELECT
        m.MonthStart,
        m.MonthEnd,
        s.IsOpen,
        DATEDIFF(MINUTE,
            CASE WHEN s.StayStart > m.MonthStart THEN s.StayStart ELSE m.MonthStart END,
            CASE WHEN s.StayEnd   < m.MonthEnd   THEN s.StayEnd   ELSE m.MonthEnd   END
        ) / 1440.0 AS OccupiedDays
    FROM Months m
    LEFT JOIN IcuStays s
        ON s.StayStart < m.MonthEnd
        AND s.StayEnd > m.MonthStart
),
Capacity AS (
    SELECT COUNT(*) AS IcuRooms
    FROM Room
    WHERE RoomType = 'ICU'
)
SELECT
    DATENAME(MONTH, t.MonthStart) AS MonthName,
    c.IcuRooms * DATEDIFF(DAY, t.MonthStart, t.MonthEnd) AS AvailableRoomDays,
    CAST(100.0 * SUM(ISNULL(t.OccupiedDays, 0))
         / (c.IcuRooms * DATEDIFF(DAY, t.MonthStart, t.MonthEnd)) AS DECIMAL(5,1)) AS OpenStaysCountedPct,
    CAST(100.0 * SUM(CASE WHEN t.IsOpen = 0 THEN t.OccupiedDays ELSE 0 END)
         / (c.IcuRooms * DATEDIFF(DAY, t.MonthStart, t.MonthEnd)) AS DECIMAL(5,1)) AS OpenStaysLeftOutPct
FROM Trimmed t
CROSS JOIN Capacity c
GROUP BY t.MonthStart, t.MonthEnd, c.IcuRooms
ORDER BY t.MonthStart;
GO

/* Q9. What is the average number of appointments per patient in the last 6 months?
       Period: July to December 2025, including cancelled visits. */
WITH PatientAppointments AS (
    SELECT
        p.PatientID,
        COUNT(a.AppointmentID) AS AppointmentCount
    FROM Patient p
    LEFT JOIN Appointment a
        ON p.PatientID = a.PatientID
        AND a.AppointmentDate BETWEEN '2025-07-01' AND '2025-12-31'
    GROUP BY p.PatientID
)
SELECT CAST(AVG(CAST(AppointmentCount AS DECIMAL(10,2))) AS DECIMAL(10,2)) AS AvgAppointmentsPerPatient
FROM PatientAppointments;
GO

/* Q10. Which patients had the highest number of appointments?
        Includes everyone tied with the tenth patient, so it can return more than 10 rows. */
SELECT TOP 10 WITH TIES
    p.PatientID,
    p.FirstName,
    p.LastName,
    COUNT(a.AppointmentID) AS TotalAppointments
FROM Patient p
JOIN Appointment a ON p.PatientID = a.PatientID
GROUP BY p.PatientID, p.FirstName, p.LastName
ORDER BY TotalAppointments DESC;
GO

/* Q11. How have appointment volumes changed over time by month?
        2025 holds completed and cancelled visits. 2026 holds only scheduled ones. */
SELECT
    YEAR(a.AppointmentDate) AS AppointmentYear,
    MONTH(a.AppointmentDate) AS AppointmentMonth,
    COUNT(a.AppointmentID) AS TotalAppointments
FROM Appointment a
GROUP BY YEAR(a.AppointmentDate), MONTH(a.AppointmentDate)
ORDER BY AppointmentYear, AppointmentMonth;
GO

/* Q12. Which doctors have the highest patient load? How does each doctor's appointment load compare with their availability?
        Availability is the weekly hours in Doctor_Schedule. Appointments of every status count. */
SELECT TOP 10
    d.DoctorID,
    d.FirstName,
    d.LastName,
    d.Specialization,
    CAST(h.WeeklyHours AS DECIMAL(5,1)) AS WeeklyScheduledHours,
    COUNT(a.AppointmentID) AS TotalAppointments
FROM Doctor d
LEFT JOIN Appointment a
    ON d.DoctorID = a.DoctorID
LEFT JOIN (
    -- One row per doctor, so the join does not repeat appointments
    SELECT
        DoctorID,
        SUM(DATEDIFF(MINUTE, StartTime, EndTime)) / 60.0 AS WeeklyHours
    FROM Doctor_Schedule
    WHERE IsActive = 1
    GROUP BY DoctorID
) h
    ON d.DoctorID = h.DoctorID
GROUP BY d.DoctorID, d.FirstName, d.LastName, d.Specialization, h.WeeklyHours
ORDER BY TotalAppointments DESC;
GO

/* Q13. Which departments have the highest number of completed appointments and the greatest overall patient demand? */
SELECT
    dep.DepartmentName,
    COUNT(a.AppointmentID) AS CompletedAppointments
FROM Appointment a
JOIN Doctor d
    ON a.DoctorID = d.DoctorID
JOIN Department dep
    ON d.DepartmentID = dep.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY dep.DepartmentName
ORDER BY CompletedAppointments DESC;
GO

/* Q14. Which departments have the most completed appointments handled by doctors?
        This is the same query as Q13, so the result is the same. */
SELECT
    dep.DepartmentName,
    COUNT(a.AppointmentID) AS CompletedAppointments
FROM Appointment a
JOIN Doctor d ON a.DoctorID = d.DoctorID
JOIN Department dep ON d.DepartmentID = dep.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY dep.DepartmentName
ORDER BY CompletedAppointments DESC;
GO

/* Q15. What is the total revenue generated by each department?
        This is the amount billed, paid or not. It counts completed visits only. */
SELECT
    dep.DepartmentName,
    SUM(b.TotalAmount) AS TotalRevenue
FROM Billing b
JOIN Appointment a ON b.AppointmentID = a.AppointmentID
JOIN Department dep ON a.DepartmentID = dep.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY dep.DepartmentName
ORDER BY TotalRevenue DESC;
GO

/* Q16. What is the revenue distribution by department and payment status?
        Counts completed visits only, as in Q15. */
SELECT
    dep.DepartmentName,
    b.PaymentStatus,
    SUM(b.TotalAmount) AS RevenueAmount
FROM Billing b
JOIN Appointment a ON b.AppointmentID = a.AppointmentID
JOIN Department dep ON a.DepartmentID = dep.DepartmentID
WHERE a.Status = 'Completed'
GROUP BY dep.DepartmentName, b.PaymentStatus
ORDER BY dep.DepartmentName, b.PaymentStatus;
GO

/* Q17. Which patients have the highest outstanding unpaid balances?
        Counts bills marked Unpaid, not Pending, for completed visits only. */
SELECT TOP 10
    p.PatientID,
    p.FirstName,
    p.LastName,
    SUM(b.TotalAmount) AS OutstandingAmount
FROM Billing b
JOIN Appointment a ON b.AppointmentID = a.AppointmentID
JOIN Patient p ON a.PatientID = p.PatientID
WHERE b.PaymentStatus = 'Unpaid'
  AND a.Status = 'Completed'
GROUP BY p.PatientID, p.FirstName, p.LastName
ORDER BY OutstandingAmount DESC;
GO

/* Q18. What are the top diagnoses recorded in completed visits? */
SELECT TOP 10
    mr.Diagnosis,
    COUNT(mr.RecordID) AS DiagnosisCount
FROM Medical_Record mr
JOIN Appointment a ON mr.AppointmentID = a.AppointmentID
WHERE a.Status = 'Completed'
GROUP BY mr.Diagnosis
ORDER BY DiagnosisCount DESC;
GO

/* Q19. Which are the top 5 most prescribed medicines? */
SELECT TOP 5
    m.MedicineName,
    COUNT(p.PrescriptionID) AS TimesPrescribed
FROM Prescription p
JOIN Medicine m ON p.MedicineID = m.MedicineID
JOIN Medical_Record mr ON p.RecordID = mr.RecordID
GROUP BY m.MedicineName
ORDER BY TimesPrescribed DESC;
GO

/* Q20. Which diagnoses are most frequently associated with specific medicines? */
SELECT TOP 15
    mr.Diagnosis,
    m.MedicineName,
    COUNT(*) AS PrescriptionCount
FROM Prescription p
JOIN Medical_Record mr ON p.RecordID = mr.RecordID
JOIN Medicine m ON p.MedicineID = m.MedicineID
GROUP BY mr.Diagnosis, m.MedicineName
ORDER BY PrescriptionCount DESC;
GO

/* Q21. What is the room utilization count by room type? */
SELECT
    r.RoomType,
    COUNT(ra.AssignmentID) AS UsageCount
FROM Room r
LEFT JOIN Room_Assignment ra ON r.RoomID = ra.RoomID
GROUP BY r.RoomType
ORDER BY UsageCount DESC;
GO

/* Q22. What percentage of rooms were occupied by room type?
        This is the share of rooms used at least once in the year, not how full they
        were. For ICU occupancy over time, see Q8. */
SELECT
    r.RoomType,
    COUNT(DISTINCT ra.RoomID) * 100.0 / COUNT(DISTINCT r.RoomID) AS OccupancyPercentage
FROM Room r
LEFT JOIN Room_Assignment ra ON r.RoomID = ra.RoomID
GROUP BY r.RoomType;
GO

/* Q23. Which departments use rooms most frequently? */
SELECT
    dep.DepartmentName,
    COUNT(ra.AssignmentID) AS RoomAssignments
FROM Room_Assignment ra
JOIN Appointment a ON ra.AppointmentID = a.AppointmentID
JOIN Department dep ON a.DepartmentID = dep.DepartmentID
GROUP BY dep.DepartmentName
ORDER BY RoomAssignments DESC;
GO

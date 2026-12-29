/* validation_checks.sql
   Checks V01, V02 and V19: did the load into SQL Server work?
   The data itself is checked in the notebooks, before anything is loaded.
   Each query returns the rows that break its rule. All queries are read-only.
*/
USE HospitalDB;
GO

/* CHECK: V01
   NAME: Every table holds the published number of rows
   TYPE: RULE
   RULE: Each of the 14 tables has exactly as many rows as its file in data/csv/.
   WHY: A load that stops part-way or runs twice shows up first as a wrong row count.
   EXPECTED: No rows.
   KNOWN_ROWS: 0
   SOURCE: data/csv/
*/
SELECT
    e.TableName,
    e.ExpectedRows,
    ISNULL(c.ActualRows, 0) AS ActualRows
FROM (VALUES
    ('Department', 9),
    ('Medicine', 58),
    ('Patient', 525),
    ('Doctor', 35),
    ('Doctor_Schedule', 154),
    ('Staff', 54),
    ('Staff_Shift', 257),
    ('Room', 67),
    ('Appointment', 20164),
    ('Medical_Record', 18001),
    ('Room_Assignment', 8230),
    ('Billing', 18701),
    ('Billing_Line_Item', 49313),
    ('Prescription', 32932)
) AS e(TableName, ExpectedRows)
LEFT JOIN (
    SELECT t.name AS TableName, SUM(p.rows) AS ActualRows
    FROM sys.tables t
    JOIN sys.partitions p
        ON p.object_id = t.object_id
        AND p.index_id IN (0, 1)
    GROUP BY t.name
) AS c
    ON c.TableName = e.TableName
WHERE ISNULL(c.ActualRows, 0) <> e.ExpectedRows
ORDER BY e.TableName;

/* CHECK: V02
   NAME: Constraints are enabled and trusted
   TYPE: RULE
   RULE: No key, unique, foreign key or CHECK constraint is disabled, and none is marked as not trusted.
   WHY: The schema already guarantees unique keys, valid references, allowed values and no double-booked slots, but only while its constraints are active.
   EXPECTED: No rows.
   KNOWN_ROWS: 0
   SOURCE: SQL Server's own lists of keys and constraints
*/
SELECT
    c.ConstraintType,
    c.TableName,
    c.ConstraintName,
    c.is_disabled,
    c.is_not_trusted
FROM (
    SELECT 'Foreign key' AS ConstraintType, OBJECT_NAME(parent_object_id) AS TableName,
           name AS ConstraintName, is_disabled, is_not_trusted
    FROM sys.foreign_keys
    UNION ALL
    SELECT 'CHECK', OBJECT_NAME(parent_object_id), name, is_disabled, is_not_trusted
    FROM sys.check_constraints
    UNION ALL
    SELECT 'Key or unique', OBJECT_NAME(object_id), name, is_disabled, 0
    FROM sys.indexes
    WHERE is_primary_key = 1 OR is_unique_constraint = 1
) AS c
WHERE c.is_disabled = 1
   OR c.is_not_trusted = 1
ORDER BY c.TableName, c.ConstraintName;

/* CHECK: V19
   NAME: The views agree with the tables they summarise
   TYPE: RULE
   RULE: v_AppointmentFact has one row per appointment and flags only open stays as admitted, v_BillingLineItemFact has one row per line item, and v_DoctorWeeklySchedule totals the same hours as Doctor_Schedule.
   WHY: Reports are built on the views, so a join that repeats or mislabels rows would give wrong answers from correct data.
   EXPECTED: No rows.
   KNOWN_ROWS: 0
   SOURCE: The three views, compared with the tables they are built from
*/
SELECT
    v.Measure,
    v.ViewValue,
    v.TableValue
FROM (
    SELECT 'Appointments' AS Measure,
           (SELECT COUNT(*) FROM v_AppointmentFact) AS ViewValue,
           (SELECT COUNT(*) FROM Appointment) AS TableValue
    UNION ALL
    SELECT 'Patients still admitted',
           (SELECT SUM(IsCurrentlyAdmitted) FROM v_AppointmentFact),
           (SELECT COUNT(*) FROM Room_Assignment WHERE DischargeDatetime IS NULL)
    UNION ALL
    SELECT 'Billing line items',
           (SELECT COUNT(*) FROM v_BillingLineItemFact),
           (SELECT COUNT(*) FROM Billing_Line_Item)
    UNION ALL
    SELECT 'Scheduled doctor hours per week',
           (SELECT SUM(WeeklyScheduledHours) FROM v_DoctorWeeklySchedule),
           (SELECT SUM(d.Hours)
            FROM (
                SELECT ROUND(SUM(DATEDIFF(MINUTE, StartTime, EndTime)) / 60.0, 1) AS Hours
                FROM Doctor_Schedule
                WHERE IsActive = 1
                GROUP BY DoctorID
            ) AS d)
) AS v
WHERE v.ViewValue <> v.TableValue
ORDER BY v.Measure;

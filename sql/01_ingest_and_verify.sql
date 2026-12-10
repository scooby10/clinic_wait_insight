-- Part 1. Run with a role allowed to create the demo database and its objects.
-- Select an available warehouse in the worksheet before running Part 2.
CREATE DATABASE IF NOT EXISTS CLINIC_OPS_INSIGHT;
CREATE SCHEMA IF NOT EXISTS CLINIC_OPS_INSIGHT.LANDING;
CREATE SCHEMA IF NOT EXISTS CLINIC_OPS_INSIGHT.INSIGHTS;  -- Semantic View, agent and alerts live here

CREATE FILE FORMAT IF NOT EXISTS CLINIC_OPS_INSIGHT.LANDING.DEMO_CSV
    TYPE = CSV
    SKIP_HEADER = 1
    TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS';

CREATE STAGE IF NOT EXISTS CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE
    FILE_FORMAT = CLINIC_OPS_INSIGHT.LANDING.DEMO_CSV;

CREATE TABLE IF NOT EXISTS CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS (
    appointment_id VARCHAR NOT NULL,
    clinic_id VARCHAR NOT NULL,
    check_in_at TIMESTAMP_NTZ NOT NULL,
    consultation_start_at TIMESTAMP_NTZ NOT NULL
);

CREATE TABLE IF NOT EXISTS CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING (
    clinic_id VARCHAR NOT NULL,
    hour_start TIMESTAMP_NTZ NOT NULL,
    clinicians_on_duty NUMBER NOT NULL
);

-- Part 2. Upload both CSVs to the root of DEMO_STAGE in Snowsight first.
LIST @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE;

COPY INTO CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS
    FROM @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE
    PATTERN = '.*appointments[.]csv([.]gz)?$'
    ON_ERROR = ABORT_STATEMENT;

COPY INTO CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING
    FROM @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE
    PATTERN = '.*clinic_staffing[.]csv([.]gz)?$'
    ON_ERROR = ABORT_STATEMENT;

-- Expected counts: 144 appointments, 24 clinic-hour staffing records.
SELECT 'APPOINTMENTS' AS source_table, COUNT(*) AS row_count
FROM CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS
UNION ALL
SELECT 'CLINIC_STAFFING', COUNT(*)
FROM CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING;

-- Compare the same clinic and check-in hour across the four demo dates.
WITH hourly_waits AS (
    SELECT
        clinic_id,
        DATE_TRUNC('hour', check_in_at) AS hour_start,
        COUNT(*) AS appointment_count,
        AVG(DATEDIFF('second', check_in_at, consultation_start_at)) / 60.0 AS avg_wait_minutes
    FROM CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS
    WHERE clinic_id = 'CLINIC_A'
        AND DATE_PART('hour', check_in_at) = 10
    GROUP BY clinic_id, DATE_TRUNC('hour', check_in_at)
)
SELECT
    waits.hour_start,
    waits.appointment_count,
    ROUND(waits.avg_wait_minutes, 2) AS avg_wait_minutes,
    staffing.clinicians_on_duty
FROM hourly_waits AS waits
LEFT JOIN CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING AS staffing
    ON waits.clinic_id = staffing.clinic_id
    AND waits.hour_start = staffing.hour_start
ORDER BY waits.hour_start;

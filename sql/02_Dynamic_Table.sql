CREATE SCHEMA IF NOT EXISTS CLINIC_OPS_INSIGHT.CURATED;

CREATE DYNAMIC TABLE IF NOT EXISTS CLINIC_OPS_INSIGHT.CURATED.APPOINTMENT_WAITS_DT
    TARGET_LAG = DOWNSTREAM
    WAREHOUSE = COMPUTE_WH
    INITIALIZE = ON_CREATE
AS
SELECT
    appointment_id,
    clinic_id,
    DATE_TRUNC('hour', check_in_at) AS hour_start,
    CASE
        WHEN consultation_start_at >= check_in_at
        THEN DATEDIFF('second', check_in_at, consultation_start_at)
    END AS wait_seconds
FROM CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS;

CREATE DYNAMIC TABLE IF NOT EXISTS CLINIC_OPS_INSIGHT.CURATED.CLINIC_HOURLY_WAIT_DT
    TARGET_LAG = '1 hour'
    WAREHOUSE = COMPUTE_WH
    INITIALIZE = ON_CREATE
AS
WITH hourly_waits AS (
    SELECT
        clinic_id,
        hour_start,
        COUNT(*) AS appointment_count,
        COUNT(wait_seconds) AS valid_wait_count,
        SUM(wait_seconds) AS total_wait_seconds
    FROM CLINIC_OPS_INSIGHT.CURATED.APPOINTMENT_WAITS_DT
    GROUP BY clinic_id, hour_start
)
SELECT
    waits.clinic_id,
    waits.hour_start,
    waits.appointment_count,
    waits.valid_wait_count,
    waits.total_wait_seconds,
    ROUND(waits.total_wait_seconds / NULLIF(waits.valid_wait_count, 0) / 60.0, 2)
        AS avg_wait_minutes,
    staffing.clinicians_on_duty
FROM hourly_waits AS waits
LEFT JOIN CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING AS staffing
    ON waits.clinic_id = staffing.clinic_id
    AND waits.hour_start = staffing.hour_start;

------------------verify------------------------------------

SELECT
    hour_start,
    appointment_count,
    valid_wait_count,
    avg_wait_minutes,
    clinicians_on_duty
FROM CLINIC_OPS_INSIGHT.CURATED.CLINIC_HOURLY_WAIT_DT
WHERE clinic_id = 'CLINIC_A'
  AND DATE_PART('hour', hour_start) = 10
ORDER BY hour_start;
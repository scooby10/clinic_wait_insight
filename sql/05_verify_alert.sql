-- Verify the latest alert independently.
-- Recomputes the spike directly from the LANDING appointment and staffing tables,
-- without the Dynamic Tables or the stored procedure, and compares the result
-- with the row in SPIKE_ALERTS. Every check should return MATCH.
-- Use it to confirm the alert before trusting the agent's summary of it.

SET check_date = (SELECT MAX(check_date) FROM CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS);
SET baseline_days = 3;

WITH raw_hours AS (
    SELECT
        a.clinic_id,
        DATE_TRUNC('hour', a.check_in_at) AS hour_start,
        COUNT(*) AS appointments,
        SUM(CASE WHEN a.consultation_start_at >= a.check_in_at
                 THEN DATEDIFF('second', a.check_in_at, a.consultation_start_at) END) AS wait_seconds,
        COUNT(CASE WHEN a.consultation_start_at >= a.check_in_at THEN 1 END) AS valid_waits
    FROM CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS AS a
    GROUP BY 1, 2
),
with_staffing AS (
    SELECT r.*, s.clinicians_on_duty
    FROM raw_hours AS r
    LEFT JOIN CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING AS s
        ON s.clinic_id = r.clinic_id AND s.hour_start = r.hour_start
),
recomputed AS (
    SELECT
        t.clinic_id,
        t.hour_start,
        t.wait_seconds / NULLIF(t.valid_waits, 0) / 60.0           AS spike_wait,
        SUM(b.wait_seconds) / NULLIF(SUM(b.valid_waits), 0) / 60.0  AS baseline_wait,
        t.appointments                                              AS spike_appointments,
        AVG(b.appointments)                                         AS baseline_appointments,
        t.clinicians_on_duty                                        AS spike_clinicians,
        AVG(b.clinicians_on_duty)                                   AS baseline_clinicians
    FROM with_staffing AS t
    JOIN with_staffing AS b
        ON  b.clinic_id = t.clinic_id
        AND DATE_PART('hour', b.hour_start) = DATE_PART('hour', t.hour_start)
        AND TO_DATE(b.hour_start) BETWEEN DATEADD('day', -$baseline_days, $check_date)
                                      AND DATEADD('day', -1, $check_date)
    WHERE TO_DATE(t.hour_start) = $check_date
    GROUP BY t.clinic_id, t.hour_start, t.wait_seconds, t.valid_waits, t.appointments, t.clinicians_on_duty
),
ranked AS (
    SELECT *, spike_wait - baseline_wait AS increase,
           ROW_NUMBER() OVER (ORDER BY spike_wait - baseline_wait DESC, clinic_id, hour_start) AS rank_on_day
    FROM recomputed
),
alert AS (
    SELECT * FROM CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS WHERE check_date = $check_date
)
SELECT 'Top clinic-hour on the day' AS check_name,
       r.clinic_id || ' ' || TO_VARCHAR(r.hour_start, 'HH24:MI') AS recomputed,
       a.clinic_id || ' ' || TO_VARCHAR(a.hour_start, 'HH24:MI') AS alert_value,
       IFF(r.clinic_id = a.clinic_id AND r.hour_start = a.hour_start, 'MATCH', 'MISMATCH') AS result
FROM ranked AS r CROSS JOIN alert AS a WHERE r.rank_on_day = 1
UNION ALL
SELECT 'Spike average wait (min)', TO_VARCHAR(ROUND(r.spike_wait, 2)), TO_VARCHAR(a.spike_avg_wait_minutes),
       IFF(ABS(r.spike_wait - a.spike_avg_wait_minutes) < 0.01, 'MATCH', 'MISMATCH')
FROM ranked AS r JOIN alert AS a ON a.clinic_id = r.clinic_id AND a.hour_start = r.hour_start
UNION ALL
SELECT 'Baseline average wait (min)', TO_VARCHAR(ROUND(r.baseline_wait, 2)), TO_VARCHAR(a.baseline_avg_wait_minutes),
       IFF(ABS(r.baseline_wait - a.baseline_avg_wait_minutes) < 0.01, 'MATCH', 'MISMATCH')
FROM ranked AS r JOIN alert AS a ON a.clinic_id = r.clinic_id AND a.hour_start = r.hour_start
UNION ALL
SELECT 'Appointments (spike / baseline avg)',
       TO_VARCHAR(r.spike_appointments) || ' / ' || TO_VARCHAR(ROUND(r.baseline_appointments, 2)),
       TO_VARCHAR(a.spike_appointments) || ' / ' || TO_VARCHAR(a.baseline_avg_appointments),
       IFF(r.spike_appointments = a.spike_appointments
           AND ABS(r.baseline_appointments - a.baseline_avg_appointments) < 0.01, 'MATCH', 'MISMATCH')
FROM ranked AS r JOIN alert AS a ON a.clinic_id = r.clinic_id AND a.hour_start = r.hour_start
UNION ALL
SELECT 'Clinicians (spike / baseline avg)',
       TO_VARCHAR(r.spike_clinicians) || ' / ' || TO_VARCHAR(ROUND(r.baseline_clinicians, 2)),
       TO_VARCHAR(a.spike_clinicians) || ' / ' || TO_VARCHAR(a.baseline_avg_clinicians),
       IFF(r.spike_clinicians = a.spike_clinicians
           AND ABS(r.baseline_clinicians - a.baseline_avg_clinicians) < 0.01, 'MATCH', 'MISMATCH')
FROM ranked AS r JOIN alert AS a ON a.clinic_id = r.clinic_id AND a.hour_start = r.hour_start;

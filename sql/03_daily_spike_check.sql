-- Daily spike check.
-- Creates the SPIKE_ALERTS table and a stored procedure that finds the clinic-hour
-- with the largest increase in average wait on a given date, compared with the same
-- clinic and clock hour over the previous days. Run after 02_Dynamic_Table.sql.

CREATE SCHEMA IF NOT EXISTS CLINIC_OPS_INSIGHT.INSIGHTS;

CREATE TABLE IF NOT EXISTS CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS (
    check_date                          DATE          NOT NULL,
    clinic_id                           VARCHAR       NOT NULL,
    hour_start                          TIMESTAMP_NTZ NOT NULL,
    spike_avg_wait_minutes              NUMBER(10,2),
    baseline_avg_wait_minutes           NUMBER(10,2),
    wait_increase_minutes               NUMBER(10,2),
    spike_appointments                  NUMBER,
    baseline_avg_appointments           NUMBER(10,2),
    spike_clinicians                    NUMBER,
    baseline_avg_clinicians             NUMBER(10,2),
    change_observed                     VARCHAR,  -- what changed alongside the spike; not a cause
    similar_staffing_normal_wait_hours  NUMBER,   -- other hours with the same or lower staffing and a normal wait
    baseline_days_found                 NUMBER,
    created_at                          TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE PROCEDURE CLINIC_OPS_INSIGHT.INSIGHTS.CHECK_DAILY_SPIKE(
    RUN_DATE              DATE   DEFAULT NULL,  -- NULL = latest date in the data
    BASELINE_DAYS         NUMBER DEFAULT 3,     -- days before RUN_DATE used as the baseline
    MIN_INCREASE_MINUTES  NUMBER DEFAULT 8      -- smallest increase that counts as a spike
)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS
$$
DECLARE
    target_date  DATE;
    alert_count  NUMBER;
    summary      VARCHAR;
BEGIN
    -- Make sure the hourly table includes the latest raw data.
    ALTER DYNAMIC TABLE CLINIC_OPS_INSIGHT.CURATED.CLINIC_HOURLY_WAIT_DT REFRESH;

    -- The demo data is historical, so default to the latest date it contains.
    -- In production, pass DATEADD('day', -1, CURRENT_DATE()) to check yesterday.
    IF (run_date IS NULL) THEN
        SELECT MAX(TO_DATE(hour_start)) INTO :target_date
        FROM CLINIC_OPS_INSIGHT.CURATED.CLINIC_HOURLY_WAIT_DT;
    ELSE
        target_date := run_date;
    END IF;

    -- Re-running a date replaces its alert instead of duplicating it.
    DELETE FROM CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS WHERE check_date = :target_date;

    INSERT INTO CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS (
        check_date, clinic_id, hour_start,
        spike_avg_wait_minutes, baseline_avg_wait_minutes, wait_increase_minutes,
        spike_appointments, baseline_avg_appointments,
        spike_clinicians, baseline_avg_clinicians,
        change_observed, similar_staffing_normal_wait_hours, baseline_days_found
    )
    WITH hourly AS (
        SELECT
            clinic_id,
            hour_start,
            TO_DATE(hour_start)            AS visit_date,
            DATE_PART('hour', hour_start)  AS clock_hour,
            appointment_count,
            total_wait_seconds,
            valid_wait_count,
            avg_wait_minutes,
            clinicians_on_duty
        FROM CLINIC_OPS_INSIGHT.CURATED.CLINIC_HOURLY_WAIT_DT
    ),
    target_hours AS (
        SELECT * FROM hourly WHERE visit_date = :target_date
    ),
    baseline AS (
        -- Same clinic and clock hour on the previous BASELINE_DAYS days.
        -- Average wait is weighted by appointments (total seconds / valid waits).
        SELECT
            t.clinic_id,
            t.hour_start,
            SUM(b.total_wait_seconds) / NULLIF(SUM(b.valid_wait_count), 0) / 60.0 AS baseline_wait,
            AVG(b.appointment_count)   AS baseline_appointments,
            AVG(b.clinicians_on_duty)  AS baseline_clinicians,
            COUNT(*)                   AS days_found
        FROM target_hours AS t
        JOIN hourly AS b
            ON  b.clinic_id  = t.clinic_id
            AND b.clock_hour = t.clock_hour
            AND b.visit_date BETWEEN DATEADD('day', -1 * :baseline_days, :target_date)
                                 AND DATEADD('day', -1, :target_date)
        GROUP BY t.clinic_id, t.hour_start
    ),
    top_spike AS (
        SELECT
            t.*,
            b.baseline_wait,
            b.baseline_appointments,
            b.baseline_clinicians,
            b.days_found,
            t.avg_wait_minutes - b.baseline_wait AS wait_increase
        FROM target_hours AS t
        JOIN baseline AS b
            ON b.clinic_id = t.clinic_id AND b.hour_start = t.hour_start
        WHERE t.avg_wait_minutes - b.baseline_wait >= :min_increase_minutes
        QUALIFY ROW_NUMBER() OVER (ORDER BY wait_increase DESC, t.clinic_id, t.hour_start) = 1
    ),
    similar_staffing AS (
        -- Hours up to the target date with the same or fewer clinicians than the spike
        -- but a wait close to normal. If there are many, low staffing alone is a weak explanation.
        SELECT s.clinic_id, s.hour_start, COUNT(h.hour_start) AS similar_hours
        FROM top_spike AS s
        LEFT JOIN hourly AS h
            ON  h.visit_date <= :target_date
            AND h.clinicians_on_duty <= s.clinicians_on_duty
            AND h.avg_wait_minutes < s.baseline_wait + :min_increase_minutes
            AND NOT (h.clinic_id = s.clinic_id AND h.hour_start = s.hour_start)
        GROUP BY s.clinic_id, s.hour_start
    )
    SELECT
        :target_date,
        s.clinic_id,
        s.hour_start,
        ROUND(s.avg_wait_minutes, 2),
        ROUND(s.baseline_wait, 2),
        ROUND(s.wait_increase, 2),
        s.appointment_count,
        ROUND(s.baseline_appointments, 2),
        s.clinicians_on_duty,
        ROUND(s.baseline_clinicians, 2),
        CASE
            WHEN s.clinicians_on_duty < s.baseline_clinicians
             AND s.appointment_count > s.baseline_appointments * 1.25 THEN 'STAFFING_DOWN_AND_VOLUME_UP'
            WHEN s.clinicians_on_duty < s.baseline_clinicians           THEN 'STAFFING_DOWN'
            WHEN s.appointment_count > s.baseline_appointments * 1.25   THEN 'VOLUME_UP'
            ELSE 'NO_STAFFING_OR_VOLUME_CHANGE'
        END,
        COALESCE(x.similar_hours, 0),
        s.days_found
    FROM top_spike AS s
    LEFT JOIN similar_staffing AS x
        ON x.clinic_id = s.clinic_id AND x.hour_start = s.hour_start;

    alert_count := SQLROWCOUNT;

    IF (alert_count = 0) THEN
        RETURN 'No spike on ' || TO_VARCHAR(target_date) || ' (threshold '
               || TO_VARCHAR(min_increase_minutes) || ' minutes).';
    END IF;

    SELECT 'Spike on ' || TO_VARCHAR(check_date) || ': ' || clinic_id || ' at '
           || TO_VARCHAR(hour_start, 'HH24:MI') || ', average wait '
           || TO_VARCHAR(baseline_avg_wait_minutes) || ' -> ' || TO_VARCHAR(spike_avg_wait_minutes)
           || ' min, appointments ' || TO_VARCHAR(baseline_avg_appointments) || ' -> ' || TO_VARCHAR(spike_appointments)
           || ', clinicians ' || TO_VARCHAR(baseline_avg_clinicians) || ' -> ' || TO_VARCHAR(spike_clinicians)
           || ', change observed: ' || change_observed || '.'
    INTO :summary
    FROM CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS
    WHERE check_date = :target_date;

    RETURN summary;
END;
$$;

-- Run it once now. With the original demo data this should report
-- CLINIC_A at 10:00 on 2026-12-04, average wait 10 -> 30 min, STAFFING_DOWN.
CALL CLINIC_OPS_INSIGHT.INSIGHTS.CHECK_DAILY_SPIKE();

SELECT * FROM CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS ORDER BY check_date DESC;

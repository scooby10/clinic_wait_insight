-- Optional: switch to the larger, realistic dataset (data/generated/).
-- 4 clinics, 09:00-16:00, 2026-12-01 to 2026-12-14, with:
--   * a volume spike    (CLINIC_B, 2026-12-13 15:00)
--   * a staffing spike  (CLINIC_A, 2026-12-14 10:00)
--   * a low-staffing hour with a normal wait (CLINIC_C, 2026-12-12 14:00)
--
-- Before running: in Snowsight, upload data/generated/appointments.csv and
-- data/generated/clinic_staffing.csv to a folder named generated/ in
-- CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE.
--
-- This replaces the original 144-row demo data in the LANDING tables. To go back,
-- truncate the tables again and rerun Part 2 of 01_ingest_and_verify.sql.

LIST @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE/generated/;

TRUNCATE TABLE CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS;
TRUNCATE TABLE CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING;

COPY INTO CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS
    FROM @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE/generated/
    PATTERN = '.*appointments[.]csv([.]gz)?$'
    ON_ERROR = ABORT_STATEMENT;

COPY INTO CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING
    FROM @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE/generated/
    PATTERN = '.*clinic_staffing[.]csv([.]gz)?$'
    ON_ERROR = ABORT_STATEMENT;

-- Expected counts: 2697 appointments, 448 clinic-hour staffing records.
SELECT 'APPOINTMENTS' AS source_table, COUNT(*) AS row_count FROM CLINIC_OPS_INSIGHT.LANDING.APPOINTMENTS
UNION ALL
SELECT 'CLINIC_STAFFING', COUNT(*) FROM CLINIC_OPS_INSIGHT.LANDING.CLINIC_STAFFING;

-- Rebuild the alert history: run the daily check for each date as if it had run every morning.
-- The procedure refreshes the Dynamic Tables itself.
TRUNCATE TABLE CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS;

EXECUTE IMMEDIATE $$
DECLARE
    d DATE DEFAULT '2026-12-02';
BEGIN
    WHILE (d <= '2026-12-14') DO
        CALL CLINIC_OPS_INSIGHT.INSIGHTS.CHECK_DAILY_SPIKE(:d);
        d := DATEADD('day', 1, d);
    END WHILE;
    RETURN 'Done';
END;
$$;

-- Expected: two alerts.
--   2026-12-13  CLINIC_B 15:00  wait 10.17 -> 19.83  VOLUME_UP
--   2026-12-14  CLINIC_A 10:00  wait 11.45 -> 28.33  STAFFING_DOWN  (similar_staffing_normal_wait_hours = 1)
SELECT check_date, clinic_id, TO_VARCHAR(hour_start, 'HH24:MI') AS hour,
       baseline_avg_wait_minutes, spike_avg_wait_minutes,
       baseline_avg_appointments, spike_appointments,
       baseline_avg_clinicians, spike_clinicians,
       change_observed, similar_staffing_normal_wait_hours
FROM CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS
ORDER BY check_date;

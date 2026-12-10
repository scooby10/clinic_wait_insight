-- Schedule the daily spike check.
-- Runs CHECK_DAILY_SPIKE every morning at 07:00 India time.
-- Needs a role with CREATE TASK on the INSIGHTS schema and the EXECUTE TASK account privilege.
-- Replace COMPUTE_WH if your warehouse has a different name.

CREATE OR REPLACE TASK CLINIC_OPS_INSIGHT.INSIGHTS.DAILY_SPIKE_CHECK_TASK
    WAREHOUSE = COMPUTE_WH
    SCHEDULE  = 'USING CRON 0 7 * * * Asia/Kolkata'
    COMMENT   = 'Finds the largest clinic-hour wait spike and records it in SPIKE_ALERTS'
AS
    -- The demo data is historical, so the procedure checks the latest date it contains.
    -- In production, check yesterday instead:
    -- CALL CLINIC_OPS_INSIGHT.INSIGHTS.CHECK_DAILY_SPIKE(DATEADD('day', -1, CURRENT_DATE()));
    CALL CLINIC_OPS_INSIGHT.INSIGHTS.CHECK_DAILY_SPIKE();

-- Tasks are created suspended. Resume it to start the schedule.
ALTER TASK CLINIC_OPS_INSIGHT.INSIGHTS.DAILY_SPIKE_CHECK_TASK RESUME;

-- For the demo, run it once now instead of waiting for 07:00.
EXECUTE TASK CLINIC_OPS_INSIGHT.INSIGHTS.DAILY_SPIKE_CHECK_TASK;

-- Check that it ran. It can take up to a minute to appear.
SELECT name, state, scheduled_time, completed_time, return_value, error_message
FROM TABLE(CLINIC_OPS_INSIGHT.INFORMATION_SCHEMA.TASK_HISTORY(
    TASK_NAME => 'DAILY_SPIKE_CHECK_TASK'))
ORDER BY scheduled_time DESC
LIMIT 5;

-- To stop the schedule after the talk:
-- ALTER TASK CLINIC_OPS_INSIGHT.INSIGHTS.DAILY_SPIKE_CHECK_TASK SUSPEND;

# Creating the Semantic View with CoCo

This follows the same flow as Snowflake's "Data Ingestion, Transformation and Delivery with CoCo" guide. `insight.sv.yaml` (deployed with `sql/03b_deploy_semantic_view.sql`) is the equivalent result, kept as a fallback.

## Steps

1. If the view already exists from `03b`, drop it so the name is free:
   ```sql
   DROP SEMANTIC VIEW IF EXISTS CLINIC_OPS_INSIGHT.INSIGHTS.CLINIC_WAIT_SEMANTIC;
   ```
2. In Snowsight, go to **AI → Analyst** and click **Create with Autopilot in Workspaces**.
3. Click **Create with CoCo** and send the prompt below. CoCo creates an editable draft; it does not publish anything.
4. Review the draft against the checklist below and fix any mismatch.
5. Paste the custom instructions below into the view's custom instructions.
6. Click **Publish** and confirm name `CLINIC_WAIT_SEMANTIC`, database `CLINIC_OPS_INSIGHT`, schema `INSIGHTS`.

## Prompt

```text
Create the semantic view with these details:

Name: CLINIC_WAIT_SEMANTIC
Location: CLINIC_OPS_INSIGHT.INSIGHTS
Source tables: CLINIC_OPS_INSIGHT.CURATED.CLINIC_HOURLY_WAIT_DT and CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS

CLINIC_HOURLY_WAIT_DT has one row per clinic per check-in hour. Use (CLINIC_ID, HOUR_START) as its unique key. Include:
- Dimensions: CLINIC from CLINIC_ID, CHECK_IN_HOUR from HOUR_START, CHECK_IN_DATE from TO_DATE(HOUR_START)
- Metric TOTAL_APPOINTMENTS = SUM(APPOINTMENT_COUNT)
- Metric AVERAGE_WAIT_MINUTES = SUM(TOTAL_WAIT_SECONDS) / NULLIF(SUM(VALID_WAIT_COUNT), 0) / 60.0
- Metric AVERAGE_CLINICIANS_ON_DUTY = AVG(CLINICIANS_ON_DUTY)

SPIKE_ALERTS has one row per date on which the daily spike check found a spike. Use CHECK_DATE as its unique key. Include:
- Dimensions: ALERT_DATE from CHECK_DATE, ALERT_CLINIC from CLINIC_ID, ALERT_HOUR from HOUR_START, CHANGE_OBSERVED
- Facts: SPIKE_AVG_WAIT_MINUTES, BASELINE_AVG_WAIT_MINUTES, WAIT_INCREASE_MINUTES, SPIKE_APPOINTMENTS, BASELINE_AVG_APPOINTMENTS, SPIKE_CLINICIANS, BASELINE_AVG_CLINICIANS, SIMILAR_STAFFING_NORMAL_WAIT_HOURS

Do not define a relationship between the two tables. Staffing is already joined to waits in CLINIC_HOURLY_WAIT_DT, and SPIKE_ALERTS is read on its own.
Add clear descriptions for every dimension, fact and metric. Describe CHANGE_OBSERVED as an observation that coincided with the spike, not a cause.
```

## Review checklist

- [ ] Both source tables are present.
- [ ] `CLINIC_HOURLY_WAIT_DT` has the unique key `(CLINIC_ID, HOUR_START)`; `SPIKE_ALERTS` has `CHECK_DATE`. Hover over a table name and click the pencil icon to check.
- [ ] No relationship between the two tables.
- [ ] Metrics `TOTAL_APPOINTMENTS`, `AVERAGE_WAIT_MINUTES` and `AVERAGE_CLINICIANS_ON_DUTY` with the formulas above. `AVERAGE_WAIT_MINUTES` must divide total seconds by valid waits, not average the hourly averages.
- [ ] The eight `SPIKE_ALERTS` facts and `CHANGE_OBSERVED` are present.
- Extra time dimensions or metrics from CoCo are fine.

## Custom instructions

Question categorization:

```text
Use this semantic view for questions about appointment volume, wait times, and clinician staffing by clinic, check-in date, or check-in hour, and for questions about the daily spike alerts.

Treat questions about what drove or contributed to a wait-time spike as requests to compare wait times, appointment volume, and staffing. Describe associations and avoid attributing causation from these data.

If a spike comparison has no clear date range or baseline, ask the user which period to compare. Questions about diagnoses, treatment outcomes, or individual clinicians are outside the scope of this view.
```

SQL generation:

```text
Use CHECK_IN_HOUR and CHECK_IN_DATE for all time filters and groupings. Assign appointments to the hour they checked in.

Use TOTAL_APPOINTMENTS for appointment volume and AVERAGE_WAIT_MINUTES for wait time. For comparisons across multiple hours or days, calculate average wait from total wait seconds divided by the total number of valid waits, then divide by 60. Avoid averaging hourly averages.

Use AVERAGE_CLINICIANS_ON_DUTY for staffing. Missing staffing values should stay null.

For spike investigations, compare each clinic and check-in hour against the same clinic and clock hour in the requested baseline period. If the baseline spans multiple days, compare the spike hour's appointment count with the baseline average count per matching clinic-hour. Rank by the increase in average wait minutes when asked for the biggest spike.

For questions about alerts, the daily check, or the latest spike report, use the SPIKE_ALERTS table. Order by ALERT_DATE descending for the latest alert, and include CHANGE_OBSERVED and SIMILAR_STAFFING_NORMAL_WAIT_HOURS when summarizing an alert.
```

## Verify

After publishing, ask Cortex Analyst: *Which clinic and check-in hour had the largest increase in average wait on December 4, 2026 compared with the same clinic and clock hour on December 1–3?* Expected: `CLINIC_A` at 10:00, wait 10 → 30 minutes, clinicians 3 → 1.

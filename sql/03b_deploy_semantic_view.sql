-- Deploy the Semantic View CLINIC_OPS_INSIGHT.INSIGHTS.CLINIC_WAIT_SEMANTIC.
-- Run after 03_daily_spike_check.sql (the view reads SPIKE_ALERTS).
-- Snowflake validates the YAML first; if it is invalid, nothing is created.

CALL SYSTEM$CREATE_SEMANTIC_VIEW_FROM_YAML(
  'CLINIC_OPS_INSIGHT.INSIGHTS',
$$
name: CLINIC_WAIT_SEMANTIC
description: "Hourly clinic operations model. One row per clinic per check-in hour, combining appointment wait times (check-in to consultation start) with clinician staffing. Staffing is already joined to appointment waits in the source Dynamic Table."
execute_as: OWNER
tables:
  - name: HOURLY_WAIT
    description: "One row per clinic per check-in hour, with appointment volume, wait time totals and clinicians on duty already joined in."
    base_table:
      database: CLINIC_OPS_INSIGHT
      schema: CURATED
      table: CLINIC_HOURLY_WAIT_DT
    unique_keys:
      - columns:
          - CLINIC_ID
          - HOUR_START
    dimensions:
      - name: CHECK_IN_DATE
        description: Calendar date of the check-in hour.
        expr: TO_DATE(HOUR_START)
        data_type: DATE
        access_modifier: public_access
      - name: CHECK_IN_HOUR
        description: Start timestamp of the check-in hour.
        expr: HOUR_START
        data_type: TIMESTAMP_NTZ(9)
        access_modifier: public_access
      - name: CLINIC
        description: Identifier of the clinic where patients checked in.
        expr: CLINIC_ID
        data_type: VARCHAR(16777216)
        access_modifier: public_access
    metrics:
      - name: AVERAGE_CLINICIANS_ON_DUTY
        description: Average number of clinicians on duty per clinic-hour.
        expr: AVG(CLINICIANS_ON_DUTY)
        access_modifier: public_access
      - name: AVERAGE_WAIT_MINUTES
        description: "Average patient wait in minutes, weighted by appointments with a valid wait time (total wait seconds / valid wait count / 60)."
        expr: "SUM(TOTAL_WAIT_SECONDS) / NULLIF(SUM(VALID_WAIT_COUNT), 0) / 60.0"
        access_modifier: public_access
      - name: TOTAL_APPOINTMENTS
        description: Total number of appointments checked in.
        expr: SUM(APPOINTMENT_COUNT)
        access_modifier: public_access
  - name: SPIKE_ALERTS
    description: "One row per date on which the daily spike check found a wait-time spike, comparing the spike hour against its baseline. Read on its own; not joined to hourly waits."
    base_table:
      database: CLINIC_OPS_INSIGHT
      schema: INSIGHTS
      table: SPIKE_ALERTS
    primary_key:
      columns:
        - CHECK_DATE
    dimensions:
      - name: ALERT_CLINIC
        description: Clinic where the wait-time spike occurred.
        expr: CLINIC_ID
        data_type: VARCHAR(16777216)
        access_modifier: public_access
      - name: ALERT_DATE
        description: Date on which the daily spike check found a spike.
        expr: CHECK_DATE
        data_type: DATE
        access_modifier: public_access
      - name: ALERT_HOUR
        description: Start timestamp of the check-in hour that spiked.
        expr: HOUR_START
        data_type: TIMESTAMP_NTZ(9)
        access_modifier: public_access
      - name: CHANGE_OBSERVED
        description: An observation (e.g. change in volume or staffing) that coincided with the spike. Describes what changed at the same time; it is not a confirmed cause of the spike.
        expr: CHANGE_OBSERVED
        data_type: VARCHAR(16777216)
        access_modifier: public_access
    facts:
      - name: BASELINE_AVG_APPOINTMENTS
        description: Average appointments for the same clinic and hour on baseline days.
        expr: BASELINE_AVG_APPOINTMENTS
        data_type: "NUMBER(10,2)"
        access_modifier: public_access
      - name: BASELINE_AVG_CLINICIANS
        description: Average clinicians on duty for the same clinic and hour on baseline days.
        expr: BASELINE_AVG_CLINICIANS
        data_type: "NUMBER(10,2)"
        access_modifier: public_access
      - name: BASELINE_AVG_WAIT_MINUTES
        description: Average wait in minutes for the same clinic and hour on comparable baseline days.
        expr: BASELINE_AVG_WAIT_MINUTES
        data_type: "NUMBER(10,2)"
        access_modifier: public_access
      - name: SIMILAR_STAFFING_NORMAL_WAIT_HOURS
        description: "Number of other clinic-hours, up to the alert date, with the same or fewer clinicians than the spike hour but a normal wait. Relevant only when CHANGE_OBSERVED includes STAFFING_DOWN; above zero means low staffing alone does not always lead to long waits."
        expr: SIMILAR_STAFFING_NORMAL_WAIT_HOURS
        data_type: "NUMBER(38,0)"
        access_modifier: public_access
      - name: SPIKE_APPOINTMENTS
        description: Number of appointments checked in during the spike hour.
        expr: SPIKE_APPOINTMENTS
        data_type: "NUMBER(38,0)"
        access_modifier: public_access
      - name: SPIKE_AVG_WAIT_MINUTES
        description: Average patient wait in minutes during the spike hour.
        expr: SPIKE_AVG_WAIT_MINUTES
        data_type: "NUMBER(10,2)"
        access_modifier: public_access
      - name: SPIKE_CLINICIANS
        description: Clinicians on duty during the spike hour.
        expr: SPIKE_CLINICIANS
        data_type: "NUMBER(38,0)"
        access_modifier: public_access
      - name: WAIT_INCREASE_MINUTES
        description: How many minutes the spike-hour average wait exceeded the baseline average wait.
        expr: WAIT_INCREASE_MINUTES
        data_type: "NUMBER(10,2)"
        access_modifier: public_access
module_custom_instructions:
  sql_generation: |-
    Use CHECK_IN_HOUR and CHECK_IN_DATE for all time filters and groupings.
    Assign appointments to the hour they checked in.

    Use TOTAL_APPOINTMENTS for appointment volume and AVERAGE_WAIT_MINUTES
    for wait time. For comparisons across multiple hours or days, calculate
    average wait from total wait seconds divided by the total number of valid
    waits, then divide by 60. Avoid averaging hourly averages.

    Use AVERAGE_CLINICIANS_ON_DUTY for staffing. This is the staffing count
    for one clinic-hour and the mean across selected clinic-hours with staffing
    data. Missing staffing values should stay null.

    For spike investigations, compare each clinic and check-in hour against
    the same clinic and clock hour in the requested baseline period. If the
    baseline spans multiple days, compare the spike hour's appointment count
    with the baseline average count per matching clinic-hour. Show the clinic,
    date, hour, average wait, appointment volume, and staffing. Rank by the
    increase in average wait minutes when asked for the biggest spike.

    For questions about alerts, the daily check, or the latest spike report,
    use the SPIKE_ALERTS table. Order by ALERT_DATE descending for the latest
    alert. Show every alert column the user asks about, and include
    CHANGE_OBSERVED and SIMILAR_STAFFING_NORMAL_WAIT_HOURS when summarizing
    an alert.
  question_categorization: |-
    Use this semantic view for questions about appointment volume, wait times,
    and clinician staffing by clinic, check-in date, or check-in hour, and for
    questions about the daily spike alerts.

    Treat questions about what drove or contributed to a wait-time spike as
    requests to compare wait times, appointment volume, and staffing.
    Describe associations and avoid attributing causation from these data.

    If a spike comparison has no clear date range or baseline, ask the user
    which period to compare. Questions about diagnoses, treatment outcomes,
    or individual clinicians are outside the scope of this view.

$$,
  FALSE
);

SHOW SEMANTIC VIEWS IN SCHEMA CLINIC_OPS_INSIGHT.INSIGHTS;

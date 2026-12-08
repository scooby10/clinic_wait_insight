# Why Did Wait Times Spike?

A Snowflake and Cortex AI proof of concept for investigating clinic wait-time spikes using synthetic appointment and staffing data.

## Ingestion, Transformation, and Delivery

```mermaid
flowchart TD
    subgraph I["Ingestion"]
        A["Synthetic appointment and staffing CSVs"] --> S["Internal stage"]
        S -->|"COPY INTO"| R["Raw appointment and staffing tables"]
    end
    subgraph T["Transformation"]
        W["Appointment-level waits"] --> H["Clinic-hour wait and staffing metrics"]
    end
    subgraph D["Delivery"]
        V["Semantic View"] --> C["Cortex Analyst and Cortex Agent"]
        C --> U["Snowflake CoWork"]
    end
    R -->|"Appointments"| W
    R -->|"Hourly staffing"| H
    H --> V
    H --> Q["SQL verification"]
```

**Ingestion**

We load two synthetic CSVs through a Snowflake internal stage using `COPY INTO`.

- **Appointments** records check-in and consultation start times for 144 appointments.
- **Clinic staffing** records clinicians on duty for 24 clinic-hours.

**Transformation**

We use **Snowflake Dynamic Tables** to calculate appointment waits and join them with staffing data.

- `APPOINTMENT_WAITS_DT` calculates wait time from check-in to consultation start.
- `CLINIC_HOURLY_WAIT_DT` groups appointments by clinic and check-in hour before joining staffing at the same level of detail.

**Delivery**

We make the results available for analysis and verify the answer in SQL.

- A **Semantic View** defines total appointments, average wait minutes, and average clinicians on duty.
- A **Cortex Agent** uses **Cortex Analyst** to query those metrics.
- **Snowflake CoWork** lets users ask where waits spiked and what changed in appointment volume and staffing.

## Run the demo

### 1. Ingestion

1. In Snowsight, select a warehouse and a role that can create the demo objects. Run Part 1 of [01_ingest_and_verify.sql](sql/01_ingest_and_verify.sql) to create the raw tables, file format, and internal stage.
2. Upload [appointments.csv](data/appointments.csv) and [clinic_staffing.csv](data/clinic_staffing.csv) to the root of `CLINIC_WAIT_DEMO.RAW.DEMO_STAGE`.
3. Run Part 2 to load both files with `COPY INTO`. Confirm there are **144 appointments** and **24 staffing records**, then run the final query to establish the SQL baseline.

### 2. Transformation

1. Run [02_Dynamic_Table.sql](sql/02_Dynamic_Table.sql). Replace `COMPUTE_WH` if your warehouse has a different name.
2. `APPOINTMENT_WAITS_DT` measures the time from check-in to consultation start. `CLINIC_HOURLY_WAIT_DT` groups appointments by clinic and check-in hour before joining staffing on those same fields.
3. Run the verification query at the end of the worksheet. At 10 a.m. for `CLINIC_A`, the average wait should be **10 minutes** on December 1–3 and **30 minutes** on December 4, 2026.

### 3. Delivery

1. Open [insight.sv.yaml](semantic/insight.sv.yaml) in the Snowsight Semantic View editor and deploy it as `CLINIC_WAIT_DEMO.ANALYTICS.CLINIC_WAIT_SEMANTIC`. The [CoCo prompt](semantic/coco_semantic_view_prompt.md) documents how the view was generated. The YAML includes the metric definitions and custom instructions.
2. Test the deployed Semantic View in Cortex Analyst using the spike question below.
3. In Agent Studio, configure `CLINIC_WAIT_AGENT` in `CLINIC_WAIT_DEMO.ANALYTICS` using the [agent instructions](agent/agent_instructions.md). Add the `CLINIC_WAIT_ANALYST` tool, select the Semantic View and query warehouse, then save and publish the agent.
4. In CoWork, ask the question below and compare the agent’s answer with the SQL baseline. Expect **CLINIC_A at 10 a.m. on December 4**, with waits rising from **10 to 30 minutes**, volume holding at **6 appointments per clinic-hour**, and staffing falling from **3 clinicians to 1**.

## Ask in CoWork

[View the Snowflake demo result](https://ai.snowflake.com/ccuzkro/pr42371/#/artifacts/share/bacf0e13-04a4-4b2d-aa32-1c8ee096a8bc)

> Which clinic and check-in hour had the largest increase in average wait on December 4, 2026 compared with the same clinic and clock hour on December 1–3? Show the top result and compare average wait, appointments per clinic-hour, and clinicians on duty.

The expected top result is **CLINIC_A at 10 a.m.**

| Metric | Dec 1–3 baseline | Dec 4 |
|---|---:|---:|
| Average wait | 10 min | 30 min |
| Appointments per clinic-hour | 6 | 6 |
| Clinicians on duty | 3 | 1 |

The staffing drop coincided with the wait-time spike. Establishing the cause would require additional evidence, such as visit durations and clinician activity during the hour.


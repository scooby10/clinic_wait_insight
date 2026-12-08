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

1. In Snowsight, select a warehouse and use a role that can create the demo objects. Run Part 1 of [the ingestion worksheet](sql/01_ingest_and_verify.sql).
2. Upload [appointments.csv](data/appointments.csv) and [clinic_staffing.csv](data/clinic_staffing.csv) to the root of `CLINIC_WAIT_DEMO.RAW.DEMO_STAGE`. Run Part 2. Expect 144 appointments and 24 staffing records.
3. Run [the transformation worksheet](sql/02_transform.sql). Change `COMPUTE_WH` to your warehouse if needed. The appointment table calculates wait from check-in to consultation start. The hourly table aggregates to one row per clinic and check-in hour before joining staffing on both fields.
4. Run [the Semantic View worksheet](sql/03_semantic_view.sql). Use its final query to verify the numbers. [The YAML definition](semantic/clinic_wait_semantic.yaml) is an alternative representation. The average wait metric divides total wait seconds by valid waits and converts to minutes.
5. In Agent Studio, create `CLINIC_WAIT_AGENT` in `CLINIC_WAIT_DEMO.ANALYTICS`. Add a Cortex Analyst tool named `CLINIC_WAIT_ANALYST` backed by `CLINIC_WAIT_SEMANTIC`. Select your query warehouse, save, and publish the agent for use in CoWork.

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


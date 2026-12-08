# Why Did Wait Times Spike?

A Snowflake and Cortex AI proof of concept for investigating clinic wait-time spikes using synthetic appointment and staffing data.

```mermaid
flowchart TD
    A["Synthetic CSVs"] --> S["Internal stage and COPY INTO"]
    S --> R["Raw appointment and staffing tables"]
    R --> D["Dynamic Tables for appointment waits and hourly metrics"]
    D --> V["Semantic View"]
    V --> C["Cortex Analyst and Cortex Agent in CoWork"]
    D --> Q["SQL verification"]
```

## Run the demo

1. In Snowsight, select a warehouse and use a role that can create the demo objects. Run Part 1 of [the ingestion worksheet](sql/01_ingest_and_verify.sql).
2. Upload [appointments.csv](data/appointments.csv) and [clinic_staffing.csv](data/clinic_staffing.csv) to the root of `CLINIC_WAIT_DEMO.RAW.DEMO_STAGE`. Run Part 2. Expect 144 appointments and 24 staffing records.
3. Run [the transformation worksheet](sql/02_transform.sql). Change `COMPUTE_WH` to your warehouse if needed. The appointment table calculates wait from check-in to consultation start. The hourly table aggregates to one row per clinic and check-in hour before joining staffing on both fields.
4. Run [the Semantic View worksheet](sql/03_semantic_view.sql). Use its final query to verify the numbers. [The YAML definition](semantic/clinic_wait_semantic.yaml) is an alternative representation. The average wait metric divides total wait seconds by valid waits and converts to minutes.
5. In Agent Studio, create `CLINIC_WAIT_AGENT` in `CLINIC_WAIT_DEMO.ANALYTICS`. Add a Cortex Analyst tool named `CLINIC_WAIT_ANALYST` backed by `CLINIC_WAIT_SEMANTIC`. Select your query warehouse, save, and publish the agent for use in CoWork.

## Ask in CoWork

> Which clinic and check-in hour had the largest increase in average wait on December 4, 2026 compared with the same clinic and clock hour on December 1–3? Show the top result and compare average wait, appointments per clinic-hour, and clinicians on duty.

The expected top result is **CLINIC_A at 10 a.m.**

| Metric | Dec 1–3 baseline | Dec 4 |
|---|---:|---:|
| Average wait | 10 min | 30 min |
| Appointments per clinic-hour | 6 | 6 |
| Clinicians on duty | 3 | 1 |

The staffing drop coincided with the wait-time spike. Establishing the cause would require additional evidence, such as visit durations and clinician activity during the hour.

Inspired by the [Snowflake data ingestion, transformation, and delivery workshop](https://www.snowflake.com/en/developers/guides/data-ingestion-transformation-delivery-coco/).

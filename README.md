# Why Did Wait Times Spike?

**From raw data to investigation with Snowflake and Cortex AI**

A proof of concept that uses a Cortex Agent to find an operational spike in clinic wait times, then checks the agent's answer against SQL before treating it as a finding.

> All data in this repository is synthetic. No patient or client data is used.

## The result

Asked to find the largest wait-time increase on December 4, 2026, the agent identified **CLINIC_A at 10 a.m.**:

| Metric | Dec 1–3 baseline | Dec 4 | Change |
|---|---:|---:|---:|
| Average wait | 10 min | 30 min | 3× |
| Appointments per clinic-hour | 6 | 6 | No change |
| Clinicians on duty | 3 | 1 | −2 |

The same numbers come back from a plain SQL query, so the answer is verified, not just generated.

**What this does and does not show.** Demand stayed flat while staffing fell, so the staffing drop is the obvious lead. It is not a proven cause. Confirming it would need more evidence, such as consultation durations and clinician activity during that hour.

## Why this approach

- **Reusable pattern.** Compare a spike period with the same clinic and clock hour in a baseline, then check whether volume or capacity changed. The same structure works for other operational metrics.
- **AI answers are checked.** Every agent answer has a SQL baseline to compare against.
- **Governed definitions.** Metrics are defined once in a Semantic View, so the agent and analysts use the same calculations.
- **Correlation stays correlation.** The agent's instructions tell it to describe staffing changes as observations and say what evidence would test a cause.

## Architecture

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

| Layer | Snowflake feature | What it does |
|---|---|---|
| Ingestion | Internal stage, `COPY INTO` | Loads two CSVs into `RAW.APPOINTMENTS` and `RAW.CLINIC_STAFFING` |
| Transformation | Dynamic Tables | `APPOINTMENT_WAITS_DT` calculates each wait from check-in to consultation start. `CLINIC_HOURLY_WAIT_DT` aggregates by clinic and check-in hour, then joins staffing at the same grain |
| Semantics | Semantic View | Defines total appointments, average wait minutes, and average clinicians on duty |
| Delivery | Cortex Analyst, Cortex Agent, Snowflake CoWork | Lets users ask questions in plain language and get answers from governed metrics |

## Dataset

| File | Rows | Contents |
|---|---:|---|
| [`appointments.csv`](data/appointments.csv) | 144 | Appointment ID, clinic, check-in time, consultation start time |
| [`clinic_staffing.csv`](data/clinic_staffing.csv) | 24 | Clinicians on duty per clinic-hour |

The data covers 2 clinics (`CLINIC_A`, `CLINIC_B`), check-in hours 9–11 a.m., from December 1 to 4, 2026. December 1–3 is the baseline, and the spike is planted at `CLINIC_A`, 10 a.m. on December 4.

## Repository layout

```text
clinic_wait_insight/
├── data/
│   ├── appointments.csv
│   └── clinic_staffing.csv
├── sql/
│   ├── 01_ingest_and_verify.sql      # raw tables, stage, COPY INTO, SQL baseline
│   └── 02_Dynamic_Table.sql          # Dynamic Tables and verification query
├── semantic/
│   ├── insight.sv.yaml               # Semantic View definition
│   └── coco_semantic_view_prompt.md  # prompt used to generate the view
└── agent/
    └── agent_instructions.md         # Cortex Agent configuration
```

## Prerequisites

- A Snowflake account with Cortex Analyst, Cortex Agents, and Snowflake CoWork available
- A role that can create databases, schemas, stages, Dynamic Tables, Semantic Views, and agents
- A warehouse. The scripts use `COMPUTE_WH`; replace it if yours has a different name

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

## Checking the AI answer

The agent's answer is accepted only when it matches the SQL baseline from the Run the demo steps. In this demo, both return the same clinic, hour, and metrics. If they ever disagree, the SQL wins and the semantic definitions or agent instructions need fixing.

## Limitations

- The data is small and synthetic, with one deliberately planted spike.
- Staffing is recorded per hour, so the data cannot show changes within an hour.
- There are no consultation durations, patient mix, or clinician activity data, so the cause cannot be tested.

## Next steps

- Add consultation end times to separate waiting time from consultation time.
- Add patient acuity or visit type to check whether case mix changed.
- Schedule the comparison so spikes are flagged automatically rather than found by asking.

## Clean up

```sql
DROP DATABASE IF EXISTS CLINIC_WAIT_DEMO;
```

Remove the agent from Agent Studio separately if it is not dropped with the database.

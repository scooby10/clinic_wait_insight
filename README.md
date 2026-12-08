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

![Cortex Agent answer in Snowflake CoWork identifying CLINIC_A at 10 a.m. on December 4](images/cowork_agent_answer.png)

*The Cortex Agent's answer in Snowflake CoWork. It names the spike, compares it with the baseline, and says the staffing drop coincided with the spike but does not prove it caused it.*

[View the agent's answer in Snowflake CoWork](https://ai.snowflake.com/ccuzkro/pr42371/#/artifacts/share/bacf0e13-04a4-4b2d-aa32-1c8ee096a8bc) (requires access to the Snowflake account)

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
├── agent/
│   └── agent_instructions.md         # Cortex Agent configuration
└── images/
    ├── cowork_agent_answer.png       # agent answer in Snowflake CoWork
    └── cowork_spike_heatmap.png      # heatmap of every clinic-hour
```

## Prerequisites

- A Snowflake account with Cortex Analyst, Cortex Agents, and Snowflake CoWork available
- A role that can create databases, schemas, stages, Dynamic Tables, Semantic Views, and agents
- A warehouse. The scripts use `COMPUTE_WH`; replace it if yours has a different name

## Run the demo

### 1. Ingest

1. In Snowsight, run **Part 1** of [`01_ingest_and_verify.sql`](sql/01_ingest_and_verify.sql). It creates `CLINIC_WAIT_DEMO`, the `RAW` schema, the CSV file format, the internal stage, and the raw tables.
2. Upload both CSVs from [`data/`](data) to the root of `CLINIC_WAIT_DEMO.RAW.DEMO_STAGE`.
3. Run **Part 2** to load the files.

**Check:** 144 rows in `APPOINTMENTS` and 24 in `CLINIC_STAFFING`. Then run the final query to get the SQL baseline.

### 2. Transform

1. Run [`02_Dynamic_Table.sql`](sql/02_Dynamic_Table.sql). It creates the `HARMONIZED` schema and both Dynamic Tables.
2. Run the verification query at the end of the script.

**Check:** For `CLINIC_A` at 10 a.m., the average wait is 10 minutes on December 1–3 and 30 minutes on December 4.

### 3. Build the Semantic View

1. Create the analytics schema if it does not exist:
   ```sql
   CREATE SCHEMA IF NOT EXISTS CLINIC_WAIT_DEMO.ANALYTICS;
   ```
2. Open [`insight.sv.yaml`](semantic/insight.sv.yaml) in the Snowsight Semantic View editor and deploy it as `CLINIC_WAIT_DEMO.ANALYTICS.CLINIC_WAIT_SEMANTIC`. The YAML includes the metric definitions and custom instructions. [`coco_semantic_view_prompt.md`](semantic/coco_semantic_view_prompt.md) records how it was generated.
3. Test it in Cortex Analyst with the question in step 5.

### 4. Configure the agent

In Agent Studio, create `CLINIC_WAIT_DEMO.ANALYTICS.CLINIC_WAIT_AGENT` using [`agent_instructions.md`](agent/agent_instructions.md):

- Add a Cortex Analyst tool named `CLINIC_WAIT_ANALYST`.
- Select the Semantic View and your warehouse.
- Paste the orchestration and response instructions.
- Save and publish.

### 5. Ask in Snowflake CoWork

Select the agent and ask:

> Which clinic and check-in hour had the largest increase in average wait on December 4, 2026 compared with the same clinic and clock hour on December 1–3? Show the top result and compare average wait, appointments per clinic-hour, and clinicians on duty.

**Check:** The top result is `CLINIC_A` at 10 a.m., and the numbers match the table under [The result](#the-result).

Follow-up questions to try:

- For that clinic and hour, how did appointments per hour and clinicians on duty compare with the baseline?
- How did average wait times vary across the 9, 10, and 11 a.m. check-in hours at each clinic on December 4?
- What could have caused the spike?

The agent should treat the last question as a request for evidence, not give a confident cause.

Asked to check every date, the agent confirmed that CLINIC_A at 10 a.m. on December 4 is the only spike. All 23 other clinic-hours stayed at a 10-minute wait with 3 clinicians:

![Heatmap of average wait by clinic-hour and date, with only CLINIC_A 10:00 on December 4 at 30 minutes](images/cowork_spike_heatmap.png)

## Checking the AI answer

The agent's answer is accepted only when it matches the SQL baseline from steps 1 and 2. In this demo, both return the same clinic, hour, and metrics. If they ever disagree, the SQL wins and the semantic definitions or agent instructions need fixing.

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

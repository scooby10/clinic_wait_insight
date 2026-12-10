# Why Did Wait Times Spike?

**Detect, explain and verify operational spikes with Snowflake and Cortex AI**

Every morning, Snowflake finds the largest clinic wait-time spike, a Cortex Agent explains it in plain English, and an independent SQL check confirms the numbers. The agent separates a spike driven by patient volume from one driven by staffing, and points out evidence that weakens the obvious explanation.

> All data in this repository is synthetic. No patient or client data is used.

## How it works

```mermaid
flowchart LR
    A["CSV files"] --> B["LANDING tables"]
    B --> C["CURATED Dynamic Tables"]
    C --> D["Daily spike check, 07:00"]
    D --> E["SPIKE_ALERTS"]
    C --> F["Semantic View"]
    E --> F
    F --> G["Cortex Agent in CoWork"]
    G --> H["Daily summary, 07:30"]
    E --> I["SQL verification"]
```

1. **Prepare.** Appointment and staffing CSVs are loaded into Snowflake. Dynamic Tables calculate each patient's wait and roll the data up to one row per clinic per check-in hour.
2. **Detect.** A stored procedure, scheduled as a Snowflake Task, compares each clinic-hour with the same clinic and clock hour on the previous 3 days. It records the largest increase in `SPIKE_ALERTS`, with what changed alongside it.
3. **Explain.** A Semantic View defines the metrics once. A Cortex Agent uses it to answer questions in Snowflake CoWork and sends a daily summary of the newest alert.
4. **Verify.** A separate SQL query recomputes the alert directly from the raw tables. Every check must return `MATCH`.

## Why this approach

- **Reusable pattern.** Compare a spike with the same unit and hour in a baseline, then check whether volume or capacity changed. The same structure fits call-centre waits, IT incidents or delivery delays.
- **SQL decides, the agent explains.** Spike detection and its numbers come from SQL. The agent explains stored results and does not recalculate them.
- **AI answers are checked.** Every alert can be recomputed from raw data and compared field by field.
- **Correlation stays correlation.** The agent describes changes as observations, names what weakens the explanation, and lists the evidence that would confirm a cause.

## Snowflake objects

Database `CLINIC_OPS_INSIGHT`:

| Schema | Objects | Purpose |
|---|---|---|
| `LANDING` | `APPOINTMENTS`, `CLINIC_STAFFING`, file format `DEMO_CSV`, stage `DEMO_STAGE` | Raw data |
| `CURATED` | Dynamic Tables `APPOINTMENT_WAITS_DT`, `CLINIC_HOURLY_WAIT_DT` | Waits per appointment and per clinic-hour |
| `INSIGHTS` | `SPIKE_ALERTS`, procedure `CHECK_DAILY_SPIKE`, task `DAILY_SPIKE_CHECK_TASK`, Semantic View `CLINIC_WAIT_SEMANTIC`, agent `CLINIC_WAIT_AGENT` | Detection, semantics and delivery |

## Datasets

| Dataset | Files | Size | What it shows |
|---|---|---|---|
| Demo | `data/appointments.csv`, `data/clinic_staffing.csv` | 144 appointments, 24 clinic-hours | 2 clinics, 9–11 a.m., Dec 1–4, 2026. One staffing spike. |
| Realistic | `data/generated/` | 2,697 appointments, 448 clinic-hours | 4 clinics, 9 a.m.–4 p.m., Dec 1–14, 2026, with normal variation. A volume spike, a staffing spike and a counterexample. |

The realistic dataset is created by [`scripts/generate_data.py`](scripts/generate_data.py) with a fixed seed, so it is the same on every run.

## Repository layout

```text
clinic_wait_insight/
├── data/
│   ├── appointments.csv              # demo dataset
│   ├── clinic_staffing.csv
│   └── generated/                    # realistic dataset
├── scripts/
│   └── generate_data.py              # recreates data/generated/
├── sql/
│   ├── 01_ingest_and_verify.sql      # database, schemas, stage, raw tables, load, SQL baseline
│   ├── 02_Dynamic_Table.sql          # Dynamic Tables and verification query
│   ├── 03_daily_spike_check.sql      # SPIKE_ALERTS table and CHECK_DAILY_SPIKE procedure
│   ├── 03b_deploy_semantic_view.sql  # deploys the Semantic View from YAML (alternative to CoCo)
│   ├── 04_schedule_task.sql          # daily task at 07:00 India time
│   ├── 05_verify_alert.sql           # recomputes the latest alert from raw data
│   └── 06_load_generated_data.sql    # switches to the realistic dataset
├── semantic/
│   ├── insight.sv.yaml               # Semantic View, generated with CoCo
│   └── coco_semantic_view_prompt.md  # CoCo prompt, review checklist, custom instructions
└── agent/
    ├── agent_instructions.md         # Cortex Agent configuration
    └── cowork_automation.md          # daily CoWork summary setup
```

## Prerequisites

- A Snowflake account with Cortex Analyst, Cortex Agents and Snowflake CoWork
- A role that can create databases, Dynamic Tables, procedures, tasks, Semantic Views and agents, with the `EXECUTE TASK` privilege
- A warehouse. The scripts use `COMPUTE_WH`; replace it in `02` and `04` if yours has a different name

## Build it

### 1. Load the data

1. Run Part 1 of [`01_ingest_and_verify.sql`](sql/01_ingest_and_verify.sql). It creates the database, the `LANDING` and `INSIGHTS` schemas, the file format, the stage and the raw tables.
2. In **Add data → Load files into a Stage**, upload `data/appointments.csv` and `data/clinic_staffing.csv` to `CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE`, leaving the path empty.
3. Run Part 2.

**Check:** 144 appointments and 24 staffing rows. The baseline query shows `CLINIC_A` at 10:00 with a 10-minute wait on Dec 1–3 and 30 minutes on Dec 4.

### 2. Build the Dynamic Tables

Run [`02_Dynamic_Table.sql`](sql/02_Dynamic_Table.sql).

**Check:** the verification query returns the same four rows for `CLINIC_A` at 10:00, with `VALID_WAIT_COUNT` = 6.

### 3. Create the daily spike check

Run [`03_daily_spike_check.sql`](sql/03_daily_spike_check.sql). It creates `SPIKE_ALERTS` and `CHECK_DAILY_SPIKE`, then runs the check once.

**Check:** one alert for `CLINIC_A`, 2026-12-04 10:00, wait 10.00 → 30.00 minutes, change observed `STAFFING_DOWN`.

### 4. Create the Semantic View

In **AI → Analyst → Create with Autopilot in Workspaces → Create with CoCo**, follow [`coco_semantic_view_prompt.md`](semantic/coco_semantic_view_prompt.md): send the prompt, review the draft against the checklist, add the custom instructions, and publish it as `CLINIC_OPS_INSIGHT.INSIGHTS.CLINIC_WAIT_SEMANTIC`. The published result is [`insight.sv.yaml`](semantic/insight.sv.yaml); [`03b_deploy_semantic_view.sql`](sql/03b_deploy_semantic_view.sql) deploys the same YAML with SQL.

**Check:** in Cortex Analyst, the December 4 spike question returns `CLINIC_A` at 10:00, 10 → 30 minutes.

### 5. Create the agent

In **AI → Agent Studio**, create `CLINIC_WAIT_AGENT` in `CLINIC_OPS_INSIGHT.INSIGHTS` using [`agent_instructions.md`](agent/agent_instructions.md): description and example questions, orchestration and response instructions, and the Semantic View as the tool `CLINIC_WAIT_ANALYST`. Turn off the Code Execution tool so every number comes from the Semantic View.

**Check:** asked to *summarize the latest spike alert*, the agent reports what happened, what changed, what weakens the explanation and what to check next, using the stored numbers.

### 6. Ask in CoWork

In **AI → Snowflake CoWork**, select the agent and ask:

> Which clinic and check-in hour had the largest increase in average wait on December 4, 2026 compared with the same clinic and clock hour on December 1–3? Show the top result and compare average wait, appointments per clinic-hour, and clinicians on duty.

| Metric | Dec 1–3 baseline | Dec 4 |
|---|---:|---:|
| Average wait | 10 min | 30 min |
| Appointments per clinic-hour | 6 | 6 |
| Clinicians on duty | 3 | 1 |

Asked about the cause, the agent describes the staffing drop as an observation and lists the evidence that would test it.

### 7. Schedule and verify

1. Run [`04_schedule_task.sql`](sql/04_schedule_task.sql). It creates `DAILY_SPIKE_CHECK_TASK` for 07:00 India time, resumes it and runs it once.
2. Run [`05_verify_alert.sql`](sql/05_verify_alert.sql).

**Check:** the task history shows `SUCCEEDED`, and all five verification rows return `MATCH`.

### 8. Set up the daily summary

Follow [`cowork_automation.md`](agent/cowork_automation.md) to create a CoWork automation that summarizes the newest alert every day at 07:30. Automations run with your default role, so make sure it can read `SPIKE_ALERTS` and the Semantic View.

### 9. Switch to the realistic dataset (optional)

1. Upload both files from `data/generated/` to the stage with the path `generated`.
2. Run [`06_load_generated_data.sql`](sql/06_load_generated_data.sql). It reloads the raw tables and replays the daily check for Dec 2–14.
3. Run `05_verify_alert.sql` again.

**Check:** 2,697 appointments, 448 staffing rows, and two alerts:

| Date | Clinic and hour | Average wait (min) | Appointments | Clinicians | Change observed |
|---|---|---|---|---|---|
| Dec 13 | `CLINIC_B`, 15:00 | 10.17 → 19.83 | 6.00 → 12 | 3 → 3 | `VOLUME_UP` |
| Dec 14 | `CLINIC_A`, 10:00 | 11.45 → 28.33 | 6.67 → 6 | 3 → 1 | `STAFFING_DOWN` |

For Dec 14, the agent points out that `CLINIC_C` had one clinician on Dec 12 at 14:00 with a normal wait, because it had only 2 appointments, so staffing alone may not explain the spike.

To return to the demo dataset, truncate `LANDING.APPOINTMENTS`, `LANDING.CLINIC_STAFFING` and `INSIGHTS.SPIKE_ALERTS`, run `REMOVE @CLINIC_OPS_INSIGHT.LANDING.DEMO_STAGE/generated/;`, then run Part 2 of `01` and then `03`.

## Questions to ask the agent

- *Summarize the latest spike alert. Have there been hours with the same low staffing but normal waits?*
- *Compare the December 13 and December 14 alerts. What was different about them?*
- *What could have caused the spike, and what evidence would confirm it?*

## Clean up

```sql
ALTER TASK CLINIC_OPS_INSIGHT.INSIGHTS.DAILY_SPIKE_CHECK_TASK SUSPEND;
DROP DATABASE IF EXISTS CLINIC_OPS_INSIGHT;
```

Delete the daily summary in the CoWork **Automations** tab, and the agent in Agent Studio if it remains.

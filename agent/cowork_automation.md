# Daily spike summary in Snowflake CoWork

The Snowflake Task in [`04_schedule_task.sql`](../sql/04_schedule_task.sql) finds the day's largest spike and writes it to `SPIKE_ALERTS` at 07:00. This CoWork automation runs about 30 minutes later: the agent reads the new alert and sends a plain-English summary.

The two steps stay separate on purpose. SQL decides whether there is a spike and records the numbers. The agent explains them. Anyone can check the summary against the stored alert with [`05_verify_alert.sql`](../sql/05_verify_alert.sql).

## Before you start

- Run [`03_daily_spike_check.sql`](../sql/03_daily_spike_check.sql) and [`04_schedule_task.sql`](../sql/04_schedule_task.sql).
- Redeploy the updated [`insight.sv.yaml`](../semantic/insight.sv.yaml) so the Semantic View includes `SPIKE_ALERTS`.
- Update the agent with the new instructions in [`agent_instructions.md`](agent_instructions.md).
- Automations run with your **default role**, not the role you are using in the chat. Make sure your default role can read `CLINIC_OPS_INSIGHT.INSIGHTS.SPIKE_ALERTS` and the Semantic View.

## Option 1: create it from the chat

1. In CoWork, select the **Clinic Wait-Time Insights** agent.
2. Ask the summary prompt below.
3. After the answer, CoWork usually offers to send it on a schedule. Reply:

   > Yes, send this to me every day at 7:30 AM India time.

4. Check that the automation appears in the **Automations** tab.

## Option 2: create it from the Automations tab

1. In the left navigation, select **Automations**, then **Create automation**.
2. **Name:** `Daily clinic wait spike summary`
3. **Agent:** Clinic Wait-Time Insights
4. **Instructions:** paste the summary prompt below.
5. **Frequency:** Daily, 07:30, time zone Asia/Kolkata.
6. Save it.

## Summary prompt

```text
Summarize the latest spike alert from the daily spike check.
1. What happened: clinic, date, hour, and the average wait before and after.
2. What changed: appointments and clinicians against the baseline.
   Describe these as observations, not causes.
3. What weakens the explanation: if staffing dropped, say how many other hours
   had the same or lower staffing with a normal wait, and compare their volume.
4. What to check next to confirm or rule out the cause.
Use the stored alert numbers exactly. If there is no alert for the latest date,
say that the daily check found no spike.
```

## For the talk

- To show it without waiting until 07:30, run `EXECUTE TASK` in `04_schedule_task.sql`, then open the automation and run it now, or ask the summary prompt in the chat.
- Run `05_verify_alert.sql` next to the agent's summary on screen. Every row should say `MATCH`.
- With the larger dataset ([`06_load_generated_data.sql`](../sql/06_load_generated_data.sql)), the latest alert is a staffing drop at CLINIC_A, and one other hour (CLINIC_C, 2026-12-12 14:00) had a single clinician with a normal wait. The agent should point this out instead of blaming staffing outright.
- Pause the automation in the **Automations** tab and suspend the task after the talk.

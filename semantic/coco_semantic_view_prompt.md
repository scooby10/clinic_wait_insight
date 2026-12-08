Here’s the **Semantic View prompt we gave to CoCo**. You can paste it directly into Snowflake CoCo.

> Create a Snowflake Semantic View with these details:
>
> - **Name:** `CLINIC_WAIT_SEMANTIC`
> - **Location:** `CLINIC_WAIT_DEMO.ANALYTICS`
> - **Source:** `CLINIC_WAIT_DEMO.HARMONIZED.CLINIC_HOURLY_WAIT_DT`
> - **Grain and primary key:** One row per clinic per check-in hour. Use `(CLINIC_ID, HOUR_START)` as the composite primary key.
> - **Dimensions:** `CLINIC` from `CLINIC_ID`, `CHECK_IN_HOUR` from `HOUR_START`, and `CHECK_IN_DATE` from `TO_DATE(HOUR_START)`.
> - **Metrics:**
>   - `TOTAL_APPOINTMENTS` = `SUM(APPOINTMENT_COUNT)`. Counts appointments in the selected clinics and hours.
>   - `AVERAGE_WAIT_MINUTES` = `SUM(TOTAL_WAIT_SECONDS) / NULLIF(SUM(VALID_WAIT_COUNT), 0) / 60.0`. Measures the average time from check-in to consultation start across appointments with valid waits.
>   - `AVERAGE_CLINICIANS_ON_DUTY` = `AVG(CLINICIANS_ON_DUTY)`. Shows the staffing count for a single clinic-hour or the average across selected clinic-hours with staffing data.
> - **Relationships:** Use a single logical table. Staffing is already joined to appointment waits in the source Dynamic Table.
> - Add clear descriptions for each dimension and metric. Return the Snowflake Semantic View YAML and a separate SQL query to verify `CLINIC_A` at 10 a.m. on December 1–4, 2026.
-- Cost evaluation. ACCOUNT_USAGE lags by up to 3 h, so evaluate T2 the next day.
-- The role needs access to SNOWFLAKE.ACCOUNT_USAGE; query 3 may need ACCOUNTADMIN.
-- Replace <:START> with the start of the measurement (UTC).

-- 1) Apply task credits per hour
SELECT start_time, end_time, task_name, database_name, credits_used
FROM SNOWFLAKE.ACCOUNT_USAGE.SERVERLESS_TASK_HISTORY
WHERE task_name ILIKE 'APPLY_MIRROR_%'
  AND start_time >= '<:START>'::timestamp_ltz
ORDER BY start_time, task_name;

-- 2) T2: credits per window. Take ws / we from the window_start records in results/t2/*.jsonl
WITH w (name, refresh_interval, load, ws, we) AS (
  SELECT * FROM VALUES
    ('W1', '30 seconds', 'idle', '<ws>'::timestamp_ltz, '<we>'::timestamp_ltz)
    -- , ... W2 to W6
)
SELECT w.name, w.refresh_interval, w.load,
       ROUND(SUM(h.credits_used), 4)                                              AS credits,
       ROUND(SUM(h.credits_used) / (DATEDIFF('minute', w.ws, w.we) / 60), 4)      AS credits_per_h,
       ROUND(SUM(h.credits_used) / (DATEDIFF('minute', w.ws, w.we) / 60) * 730 * 3.90, 0) AS usd_per_month_enterprise
FROM w
LEFT JOIN SNOWFLAKE.ACCOUNT_USAGE.SERVERLESS_TASK_HISTORY h
  ON h.task_name ILIKE 'APPLY_MIRROR%BENCH%'          -- check the exact name with query 1
 AND h.start_time >= w.ws AND h.start_time < w.we     -- a row belongs to the window it starts in
GROUP BY 1, 2, 3, w.ws, w.we
ORDER BY 1;

-- 3) Number and duration of apply runs (may need ACCOUNTADMIN)
SELECT DATE_TRUNC('hour', scheduled_time) AS hour, name, state,
       COUNT(*) AS runs,
       ROUND(AVG(DATEDIFF('millisecond', query_start_time, completed_time)) / 1000, 1) AS avg_s
FROM TABLE(SNOWFLAKE.INFORMATION_SCHEMA.TASK_HISTORY(
       SCHEDULED_TIME_RANGE_START => DATEADD('day', -2, CURRENT_TIMESTAMP()), RESULT_LIMIT => 10000))
WHERE name ILIKE 'APPLY_MIRROR_%'
GROUP BY 1, 2, 3 ORDER BY 1, 2;

-- 4) Postgres instance compute
SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.POSTGRES_COMPUTE_USAGE_HISTORY
WHERE start_time >= '<:START>'::timestamp_ltz   -- add a filter on the instance name
ORDER BY start_time;

-- 5) Cost of the measurement itself (polling)
SELECT start_time, credits_used FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
WHERE warehouse_name = 'BENCH_WH' AND start_time >= '<:START>'::timestamp_ltz ORDER BY 1;

-- 6) Storage of the target database
SELECT usage_date, database_name, average_database_bytes / POWER(1024, 2) AS mb
FROM SNOWFLAKE.ACCOUNT_USAGE.DATABASE_STORAGE_USAGE_HISTORY
WHERE database_name = 'BENCH_MIRROR' AND usage_date >= DATEADD('day', -3, CURRENT_DATE())
ORDER BY 1, 2;

-- 7) Hidden cost: storage churn of the target tables (delete + append => Time Travel / Fail-safe)
SELECT table_schema, table_name, is_transient,
       ROUND(active_bytes / POWER(1024, 2), 1)       AS active_mb,
       ROUND(time_travel_bytes / POWER(1024, 2), 1)  AS time_travel_mb,
       ROUND(failsafe_bytes / POWER(1024, 2), 1)     AS failsafe_mb
FROM SNOWFLAKE.ACCOUNT_USAGE.TABLE_STORAGE_METRICS
WHERE table_catalog = 'BENCH_MIRROR' AND deleted = FALSE
ORDER BY 1, 2;

-- 8) Postgres storage (change logs, meta log, data)
SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.POSTGRES_STORAGE_USAGE_HISTORY
WHERE usage_date >= DATEADD('day', -3, CURRENT_DATE()) ORDER BY 1;

-- 9) Cross-check: credits by service type over the measurement days
SELECT usage_date, service_type, ROUND(SUM(credits_used), 3) AS credits
FROM SNOWFLAKE.ACCOUNT_USAGE.METERING_DAILY_HISTORY
WHERE usage_date >= '<:START>'::date
GROUP BY 1, 2 ORDER BY 1, 3 DESC;

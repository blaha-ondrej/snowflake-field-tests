-- Order: stop the load -> mirror -> instance -> warehouse.

-- In Postgres: make sure the T2 job is gone
-- SELECT cron.unschedule('bench_t2') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'bench_t2');

-- In Snowflake. drop_target_database => TRUE also deletes the mirrored data.
CALL SNOWFLAKE.POSTGRES.DROP_MIRROR('bench_mirror', drop_target_database => TRUE);
DROP POSTGRES INSTANCE IF EXISTS PG_BENCH;
DROP WAREHOUSE IF EXISTS BENCH_WH;

SHOW POSTGRES INSTANCES;
CALL SNOWFLAKE.POSTGRES.LIST_MIRRORS();

-- As ACCOUNTADMIN:
-- DROP RESOURCE MONITOR IF EXISTS BENCH_RM;

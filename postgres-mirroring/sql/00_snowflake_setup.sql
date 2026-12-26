-- Snowflake side of the benchmark. Replace PG_ADMIN and the sample addresses first.
-- The role that creates the instance must also manage the mirror.

-- 1) Privileges (ACCOUNTADMIN, once)
USE ROLE ACCOUNTADMIN;
GRANT CREATE POSTGRES INSTANCE ON ACCOUNT TO ROLE PG_ADMIN;
GRANT CREATE NETWORK POLICY ON ACCOUNT TO ROLE PG_ADMIN;
GRANT CREATE WAREHOUSE ON ACCOUNT TO ROLE PG_ADMIN;
GRANT APPLICATION ROLE SNOWFLAKE.POSTGRES_MIRROR_ADMIN TO ROLE PG_ADMIN;

-- Cost guard for the polling warehouse. It does not cover the serverless apply task.
CREATE RESOURCE MONITOR IF NOT EXISTS BENCH_RM
  WITH CREDIT_QUOTA = 8 FREQUENCY = NEVER START_TIMESTAMP = IMMEDIATELY
  TRIGGERS ON 75 PERCENT DO NOTIFY ON 100 PERCENT DO SUSPEND;

-- 2) Polling warehouse
USE ROLE PG_ADMIN;
CREATE WAREHOUSE IF NOT EXISTS BENCH_WH
  WAREHOUSE_SIZE = XSMALL AUTO_SUSPEND = 60 AUTO_RESUME = TRUE INITIALLY_SUSPENDED = TRUE;
USE ROLE ACCOUNTADMIN;
ALTER WAREHOUSE BENCH_WH SET RESOURCE_MONITOR = BENCH_RM;
USE ROLE PG_ADMIN;

-- 3) Network policy: Snowflake egress ranges for your region + your client IP.
--    Real ranges: SELECT SYSTEM$GET_SNOWFLAKE_EGRESS_IP_RANGES();
--    MY_DB.MY_SCHEMA must exist and PG_ADMIN needs CREATE NETWORK RULE on the schema.
CREATE NETWORK RULE MY_DB.MY_SCHEMA.PG_INGRESS
  TYPE = IPV4 MODE = POSTGRES_INGRESS
  VALUE_LIST = ('192.0.2.0/24', '203.0.113.10/32');   -- documentation placeholders
CREATE NETWORK POLICY PG_BENCH_POLICY
  ALLOWED_NETWORK_RULE_LIST = ('MY_DB.MY_SCHEMA.PG_INGRESS');

-- 4) Instance. STANDARD_M = 1 vCPU / 4 GB, the smallest one that supports mirroring.
--    The output contains the passwords and shows them only once.
CREATE POSTGRES INSTANCE PG_BENCH
  COMPUTE_FAMILY = 'STANDARD_M'
  STORAGE_SIZE_GB = 50
  AUTHENTICATION_AUTHORITY = POSTGRES
  POSTGRES_VERSION = 18
  NETWORK_POLICY = 'PG_BENCH_POLICY';

-- Wait for READY (CREATE_MIRROR fails while the instance is FINALIZING)
SHOW POSTGRES INSTANCES LIKE 'PG_BENCH';
GRANT USAGE ON POSTGRES INSTANCE PG_BENCH TO APPLICATION SNOWFLAKE;

-- 5) Now run 01_postgres_setup.sql in Postgres and the T3 baseline (t3_source_impact.py --no-mirror).

-- 6) Mirror. The target database name can never be reused, not even after DROP_MIRROR.
--    postgres_schemas also picks up tables created later in the schema.
CALL SNOWFLAKE.POSTGRES.CREATE_MIRROR(
    mirror_name       => 'bench_mirror',
    postgres_instance => 'PG_BENCH',
    postgres_database => 'postgres',
    target_database   => 'BENCH_MIRROR',
    postgres_schemas  => ['bench'],
    refresh_interval  => '30 seconds'
);

-- Repeat until every table is REPLICATING
CALL SNOWFLAKE.POSTGRES.LIST_MIRRORED_TABLES('bench_mirror');
CALL SNOWFLAKE.POSTGRES.DESCRIBE_MIRROR('bench_mirror');

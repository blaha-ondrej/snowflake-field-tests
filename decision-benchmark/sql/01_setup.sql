-- Schemas. Run: run_sql.py 01_setup.sql --run setup, then load the data with load_data.py.
USE WAREHOUSE DECISION_LAB_WH;
USE DATABASE DECISION_LAB;
-- DATA = input samples, PILOT = pilot results (100 rows per dataset), MAIN = full run
CREATE SCHEMA IF NOT EXISTS DATA;
CREATE SCHEMA IF NOT EXISTS PILOT;
CREATE SCHEMA IF NOT EXISTS MAIN;
-- run_sql.py sets USE_CACHED_RESULT = FALSE for every session.

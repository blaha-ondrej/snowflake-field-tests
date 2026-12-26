-- =====================================================================
-- THROUGHPUT of the fast and the full model on 100 / 500 / 2,000 rows
-- BANKING77 train, 16 classes. Compare elapsed time and rows/s in QUERY_HISTORY.
-- The order is interleaved (fast, full, fast, ...) so the time of day favours neither model.
-- Only meaningful with --run main. About 2,600 calls per model.
-- =====================================================================
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T10:b77_16:snowflake-decision-fast:n100';
CREATE OR REPLACE TABLE T10_FAST_100 AS
SELECT id, AI_COMPLETE(model => 'snowflake-decision-fast',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_16_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TRAIN WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(100, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T10:b77_16:snowflake-decision:n100';
CREATE OR REPLACE TABLE T10_FULL_100 AS
SELECT id, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_16_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TRAIN WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(100, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T10:b77_16:snowflake-decision-fast:n500';
CREATE OR REPLACE TABLE T10_FAST_500 AS
SELECT id, AI_COMPLETE(model => 'snowflake-decision-fast',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_16_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TRAIN WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(500, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T10:b77_16:snowflake-decision:n500';
CREATE OR REPLACE TABLE T10_FULL_500 AS
SELECT id, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_16_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TRAIN WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(500, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T10:b77_16:snowflake-decision-fast:n2000';
CREATE OR REPLACE TABLE T10_FAST_2000 AS
SELECT id, AI_COMPLETE(model => 'snowflake-decision-fast',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_16_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TRAIN WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(2000, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T10:b77_16:snowflake-decision:n2000';
CREATE OR REPLACE TABLE T10_FULL_2000 AS
SELECT id, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_16_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TRAIN WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(2000, {MAXN}));

ALTER SESSION UNSET QUERY_TAG;

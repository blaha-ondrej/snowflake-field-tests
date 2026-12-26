-- =====================================================================
-- CHOICE: BANKING77 with 32 intents, 1,000 rows (pilot: 100)
-- Each block = one method = one query with its own QUERY_TAG (costs come from the usage views).
-- Output: {RUN}.B77_<METHOD>_<N> (id, label, raw).
-- run_sql.py fills in the placeholders (lib.templates).
-- Rows are limited in a SUBQUERY so that an AI function never runs over the whole table.
-- All methods see the options in the same alphabetical order as Decision (TO_JSON sorts keys).
-- =====================================================================

-- ---------- Snowflake Decision (full model), 32 classes ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:snowflake-decision';
CREATE OR REPLACE TABLE B77_DECISION_32 AS
SELECT id, label,
  AI_COMPLETE(
    model => 'snowflake-decision',
    prompt => TO_JSON({
      'state': text,
      'questions': {'q1': {
        'type': 'choice',
        'instructions': 'Which banking customer-support intent does this customer message express?',
        'criteria': {B77_32_CRITERIA}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- ---------- Decision vs. Decision-fast on 16 and 8 classes (fast accepts at most 16) ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_16:snowflake-decision';
CREATE OR REPLACE TABLE B77_DECISION_16 AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_16_CRITERIA}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_16:snowflake-decision-fast';
CREATE OR REPLACE TABLE B77_DECISIONFAST_16 AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision-fast',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_16_CRITERIA}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- the same 16-class subset for AI_CLASSIFY and LLM_A
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_16:ai_classify';
CREATE OR REPLACE TABLE B77_AICLASSIFY_16 AS
SELECT id, label,
  AI_CLASSIFY(text, {B77_16_CATS},
    {'task_description': 'Identify the banking customer-support intent of the customer message'},
    TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_16:{LLM_A}';
CREATE OR REPLACE TABLE B77_LLMA_16 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_16_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_16_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST WHERE ARRAY_CONTAINS(label::VARIANT, {B77_16_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_8:snowflake-decision';
CREATE OR REPLACE TABLE B77_DECISION_8 AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_8_CRITERIA}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST WHERE ARRAY_CONTAINS(label::VARIANT, {B77_8_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_8:snowflake-decision-fast';
CREATE OR REPLACE TABLE B77_DECISIONFAST_8 AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision-fast',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_8_CRITERIA}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST WHERE ARRAY_CONTAINS(label::VARIANT, {B77_8_LABELSET})
      QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- ---------- AI_CLASSIFY (same descriptions and order as the criteria), 32 classes ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:ai_classify';
CREATE OR REPLACE TABLE B77_AICLASSIFY_32 AS
SELECT id, label,
  AI_CLASSIFY(text, {B77_32_CATS},
    {'task_description': 'Identify the banking customer-support intent of the customer message'},
    TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- ---------- LLM + structured output (enum) + self-reported confidence ----------
-- LLM_A (cheap Claude), LLM_B (cheap OpenAI), LLM_C (open weights), LLM_TOP (quality ceiling)
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:{LLM_A}';
CREATE OR REPLACE TABLE B77_LLMA_32 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- does asking for a confidence change accuracy? LLM_A without it
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:{LLM_A}:noconf';
CREATE OR REPLACE TABLE B77_LLMA_NOCONF_32 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU} || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}},
      'required': ['label'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:{LLM_B}';
CREATE OR REPLACE TABLE B77_LLMB_32 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_B}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:{LLM_C}';
CREATE OR REPLACE TABLE B77_LLMC_32 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_C}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- quality ceiling, only 500 rows because of the price
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_32:{LLM_TOP}';
CREATE OR REPLACE TABLE B77_LLMTOP_32 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_TOP}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(500, {MAXN}));

-- ---------- Self-consistency (LLM_A, temperature 0.7, 5 samples), 300 rows ----------
-- Probability = share of votes. 5 rows per message = 5 independent calls
-- (non-zero temperature, so the AI cache is not used).
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T3:b77_32:{LLM_A}:sc5';
CREATE OR REPLACE TABLE B77_LLMA_SC5_32 AS
WITH src AS (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN})),
s AS (SELECT id, label, text, seq.k FROM src, (SELECT SEQ4() + 1 AS k FROM TABLE(GENERATOR(ROWCOUNT => 5))) seq)
SELECT id, label, k,
  AI_COMPLETE(
    model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU} || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0.7, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}},
      'required': ['label'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM s;

-- ---------- Embeddings for the supervised baseline (train + test); logistic regression in score.py ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77:embed-multilingual-e5-large';
CREATE OR REPLACE TABLE B77_EMBED AS
SELECT id, label, 'test' AS split, AI_EMBED('multilingual-e5-large', 'query: ' || text)::ARRAY AS emb
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN})
UNION ALL
SELECT id, label, 'train', AI_EMBED('multilingual-e5-large', 'query: ' || text)::ARRAY
FROM DECISION_LAB.DATA.B77_TRAIN;

ALTER SESSION UNSET QUERY_TAG;

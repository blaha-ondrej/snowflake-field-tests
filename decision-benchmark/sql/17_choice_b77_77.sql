-- =====================================================================
-- CHOICE: BANKING77 with ALL 77 intents
-- The public preview of Decision allows 2-255 options (private preview: 32), so this uses the whole
-- official test set: 3,080 rows (77 x 40), shuffled by prepare_b77_77.py.
-- Tables {RUN}.B77A_<METHOD>_77. Options in alphabetical order for all methods (like TO_JSON).
-- Rows by price: Decision, Jev, LLM_A, LLM_C, embeddings = full set; LLM_B and AI_CLASSIFY = 1,000;
-- LLM_TOP = 500. The data is shuffled, so the first N rows are a random sample.
-- =====================================================================

-- ---------- Snowflake Decision (full model) ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:snowflake-decision';
CREATE OR REPLACE TABLE B77A_DECISION_77 AS
SELECT id, label,
  AI_COMPLETE(
    model => 'snowflake-decision',
    prompt => TO_JSON({
      'state': text,
      'questions': {'q1': {
        'type': 'choice',
        'instructions': 'Which banking customer-support intent does this customer message express?',
        'criteria': {B77_77_CRITERIA}}}}),
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- ---------- fast: gone from the public preview docs, limited to 16 options, so only a 100-row probe ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:snowflake-decision-fast';
CREATE OR REPLACE TABLE B77A_DECISIONFAST_77 AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision-fast',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_77_CRITERIA}}}}),
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(100, {MAXN}));

-- ---------- Jev through the External Access UDF ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T9:b77_77:jev-udf';
CREATE OR REPLACE TABLE B77A_JEVUDF_77 AS
SELECT id, label,
  DECISION_LAB.DATA.JEV_DECIDE({
    'model': '{JEV_MODEL}',
    'state': text,
    'questions': {'q1': {
      'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_77_CRITERIA}}}}) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- ---------- AI_CLASSIFY (1,000 rows; expensive with 77 descriptions) ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:ai_classify';
CREATE OR REPLACE TABLE B77A_AICLASSIFY_77 AS
SELECT id, label,
  AI_CLASSIFY(text, {B77_77_CATS},
    {'task_description': 'Identify the banking customer-support intent of the customer message'},
    TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(1000, {MAXN}));

-- ---------- LLM + structured output (enum) + self-reported confidence ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:{LLM_A}';
CREATE OR REPLACE TABLE B77A_LLMA_77 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_77_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_77_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:{LLM_B}';
CREATE OR REPLACE TABLE B77A_LLMB_77 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_B}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_77_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_77_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(1000, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:{LLM_C}';
CREATE OR REPLACE TABLE B77A_LLMC_77 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_C}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_77_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_77_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- quality ceiling, only 500 rows because of the price
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:{LLM_TOP}';
CREATE OR REPLACE TABLE B77A_LLMTOP_77 AS
SELECT id, label,
  AI_COMPLETE(
    model => '{LLM_TOP}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_77_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_77_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(500, {MAXN}));

-- ---------- Embeddings for the supervised baseline (full train set of 10,003 rows + test) ----------
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:b77_77:embed-multilingual-e5-large';
CREATE OR REPLACE TABLE B77A_EMBED AS
SELECT id, label, 'test' AS split, AI_EMBED('multilingual-e5-large', 'query: ' || text)::ARRAY AS emb
FROM (SELECT * FROM DECISION_LAB.DATA.B77A_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN})
UNION ALL
SELECT id, label, 'train', AI_EMBED('multilingual-e5-large', 'query: ' || text)::ARRAY
FROM DECISION_LAB.DATA.B77A_TRAIN;

ALTER SESSION UNSET QUERY_TAG;

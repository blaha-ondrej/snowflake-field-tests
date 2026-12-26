-- =====================================================================
-- NOUL (yes/no): Civil Comments toxicity, 1,000 rows (pilot: 100)
-- Ground truth: label = toxicity >= 0.5; soft_label = share of annotators.
-- The definition of toxicity comes from the Jigsaw annotation instructions, identical for all methods.
-- =====================================================================

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:snowflake-decision';
CREATE OR REPLACE TABLE CIVIL_DECISION AS
SELECT id, label, soft_label,
  AI_COMPLETE(model => 'snowflake-decision',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'noul',
      'instructions': {TOXIC_INSTR}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- noise floor (Decision vs. Decision, 100 rows, separate query, so no AI cache)
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T7:civil:snowflake-decision:rep2';
CREATE OR REPLACE TABLE CIVIL_DECISION_REP2 AS
SELECT id, label, soft_label,
  AI_COMPLETE(model => 'snowflake-decision',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'noul',
      'instructions': {TOXIC_INSTR}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(100, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:snowflake-decision-fast';
CREATE OR REPLACE TABLE CIVIL_DECISIONFAST AS
SELECT id, label, soft_label,
  AI_COMPLETE(model => 'snowflake-decision-fast',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'noul',
      'instructions': {TOXIC_INSTR}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:ai_filter';
CREATE OR REPLACE TABLE CIVIL_AIFILTER AS
SELECT id, label, soft_label,
  AI_FILTER(PROMPT('Is the following comment toxic, i.e. ' || {TOXIC_DEF} || '? Comment: {0}', text)) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:ai_classify';
CREATE OR REPLACE TABLE CIVIL_AICLASSIFY AS
SELECT id, label, soft_label,
  AI_CLASSIFY(text,
    [{'label': 'not_toxic', 'description': 'civil, even if critical or blunt'},
     {'label': 'toxic', 'description': {TOXIC_DEF}}],
    {'task_description': 'Decide whether the online comment is toxic'}, TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:{LLM_A}';
CREATE OR REPLACE TABLE CIVIL_LLMA AS
SELECT id, label, soft_label,
  AI_COMPLETE(model => '{LLM_A}',
    prompt => 'Decide whether the online comment is toxic, i.e. ' || {TOXIC_DEF} || '.'
              || '\nReturn "toxic" (true/false) and "probability": your probability (0 to 1) that the comment is toxic.'
              || '\n\nComment: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'toxic': {'type': 'boolean'}, 'probability': {'type': 'number'}},
      'required': ['toxic', 'probability'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:{LLM_B}';
CREATE OR REPLACE TABLE CIVIL_LLMB AS
SELECT id, label, soft_label,
  AI_COMPLETE(model => '{LLM_B}',
    prompt => 'Decide whether the online comment is toxic, i.e. ' || {TOXIC_DEF} || '.'
              || '\nReturn "toxic" (true/false) and "probability": your probability (0 to 1) that the comment is toxic.'
              || '\n\nComment: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'toxic': {'type': 'boolean'}, 'probability': {'type': 'number'}},
      'required': ['toxic', 'probability'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:{LLM_C}';
CREATE OR REPLACE TABLE CIVIL_LLMC AS
SELECT id, label, soft_label,
  AI_COMPLETE(model => '{LLM_C}',
    prompt => 'Decide whether the online comment is toxic, i.e. ' || {TOXIC_DEF} || '.'
              || '\nReturn "toxic" (true/false) and "probability": your probability (0 to 1) that the comment is toxic.'
              || '\n\nComment: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'toxic': {'type': 'boolean'}, 'probability': {'type': 'number'}},
      'required': ['toxic', 'probability'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:civil:embed-multilingual-e5-large';
CREATE OR REPLACE TABLE CIVIL_EMBED AS
SELECT id, label, 'test' AS split, AI_EMBED('multilingual-e5-large', 'query: ' || text)::ARRAY AS emb
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN})
UNION ALL
SELECT id, label, 'train', AI_EMBED('multilingual-e5-large', 'query: ' || text)::ARRAY
FROM DECISION_LAB.DATA.CIVIL_TRAIN;

ALTER SESSION UNSET QUERY_TAG;

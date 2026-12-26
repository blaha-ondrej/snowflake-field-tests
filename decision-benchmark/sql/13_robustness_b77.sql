-- =====================================================================
-- ROBUSTNESS and DETERMINISM: BANKING77 with 32 intents, first 300 rows (pilot: 100)
-- V0 = B77_DECISION_32, options in alphabetical order of the original keys. Variants:
--   V6  repeat of V0 in a separate query = NOISE FLOOR for all answer flips
--   V1  pure rename: neutral keys o01..o32 in the same order as V0 (vs. V0)
--   V2  neutral keys, reversed order of descriptions (vs. V1 = pure order effect)
--   V3  neutral keys, random permutation (vs. V1)
--   V4  original keys, JSON string built by hand in REVERSED order (vs. V5)
--   V5  original keys, hand-built JSON in alphabetical order (control, should match V0 up to noise)
--   V7  question id "intent" instead of "q1" (vs. V0)
--   L0  repeat of LLM_A (LLM noise floor), L3 LLM_A with a shuffled list
-- =====================================================================

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V1';
CREATE OR REPLACE TABLE T5_DECISION_V1 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_V1_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V2';
CREATE OR REPLACE TABLE T5_DECISION_V2 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_V2_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V3';
CREATE OR REPLACE TABLE T5_DECISION_V3 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_V3_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

-- V4/V5: prompt as a hand-built JSON string (TO_JSON(text::VARIANT) escapes the state)
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V4';
CREATE OR REPLACE TABLE T5_DECISION_V4 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => '{"state":' || TO_JSON(text::VARIANT)
         || ',"questions":{"q1":{"type":"choice","instructions":"Which banking customer-support intent does this customer message express?","criteria":'
         || {B77_V4_CRITERIA_JSON} || '}}}',
  return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V5';
CREATE OR REPLACE TABLE T5_DECISION_V5 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => '{"state":' || TO_JSON(text::VARIANT)
         || ',"questions":{"q1":{"type":"choice","instructions":"Which banking customer-support intent does this customer message express?","criteria":'
         || {B77_V5_CRITERIA_JSON} || '}}}',
  return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V6';
CREATE OR REPLACE TABLE T5_DECISION_V6 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_32_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:snowflake-decision:V7';
CREATE OR REPLACE TABLE T5_DECISION_V7 AS
SELECT id, label, AI_COMPLETE(model => 'snowflake-decision',
  prompt => TO_JSON({'state': text, 'questions': {'intent': {'type': 'choice',
    'instructions': 'Which banking customer-support intent does this customer message express?',
    'criteria': {B77_32_CRITERIA}}}}), return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:{LLM_A}:L0';
CREATE OR REPLACE TABLE T5_LLMA_L0 AS
SELECT id, label,
  AI_COMPLETE(model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T5:b77_32:{LLM_A}:L3';
CREATE OR REPLACE TABLE T5_LLMA_L3 AS
SELECT id, label,
  AI_COMPLETE(model => '{LLM_A}',
    prompt => 'Classify the banking customer-support message into exactly one intent.\nIntents:\n'
              || {B77_32_MENU_SHUFFLED}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the chosen intent is correct.'
              || '\n\nMessage: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'label': {'type': 'string', 'enum': {B77_32_KEYS}}, 'confidence': {'type': 'number'}},
      'required': ['label', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(300, {MAXN}));

ALTER SESSION UNSET QUERY_TAG;

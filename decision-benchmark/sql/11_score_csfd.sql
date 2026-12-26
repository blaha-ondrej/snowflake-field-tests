-- =====================================================================
-- SCORE: Czech film reviews (CSFD), 0-5 stars, 500 rows (pilot: 100)
-- Decision: score with 6 levels, instructions in English and in Czech.
-- Alternatives: AI_CLASSIFY (6 labels), AI_SENTIMENT (indicative only: Czech is not officially
-- supported and it returns categories), LLMs with enum '0'..'5', embeddings + multinomial logistic regression.
-- =====================================================================

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:snowflake-decision';
CREATE OR REPLACE TABLE CSFD_DECISION_EN AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'score',
      'instructions': 'This is a Czech movie review from the ČSFD website. How many stars (0–5) did the reviewer give the movie?',
      'criteria': {CSFD_LEVELS_EN}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T8:csfd:snowflake-decision:cz';
CREATE OR REPLACE TABLE CSFD_DECISION_CZ AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'score',
      'instructions': 'Recenze filmu z ČSFD. Kolik hvězdiček (0–5) dal recenzent filmu?',
      'criteria': {CSFD_LEVELS_CZ}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:snowflake-decision-fast';
CREATE OR REPLACE TABLE CSFD_DECISIONFAST_EN AS
SELECT id, label,
  AI_COMPLETE(model => 'snowflake-decision-fast',
    prompt => TO_JSON({'state': text, 'questions': {'q1': {'type': 'score',
      'instructions': 'This is a Czech movie review from the ČSFD website. How many stars (0–5) did the reviewer give the movie?',
      'criteria': {CSFD_LEVELS_EN}}}}),
    return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:ai_classify';
CREATE OR REPLACE TABLE CSFD_AICLASSIFY AS
SELECT id, label,
  AI_CLASSIFY(text, {CSFD_STAR_CATS},
    {'task_description': 'Czech movie review: predict how many stars (0-5) the reviewer gave'},
    TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:ai_sentiment';
CREATE OR REPLACE TABLE CSFD_AISENTIMENT AS
SELECT id, label, AI_SENTIMENT(text) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:{LLM_A}';
CREATE OR REPLACE TABLE CSFD_LLMA AS
SELECT id, label,
  AI_COMPLETE(model => '{LLM_A}',
    prompt => 'This is a Czech movie review from the ČSFD website. Predict how many stars (0–5) the reviewer gave.\nScale:\n'
              || {CSFD_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the star count is exactly right.'
              || '\n\nReview: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'stars': {'type': 'string', 'enum': ['0', '1', '2', '3', '4', '5']}, 'confidence': {'type': 'number'}},
      'required': ['stars', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- quality ceiling on Czech, 500 rows
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:{LLM_TOP}';
CREATE OR REPLACE TABLE CSFD_LLMTOP AS
SELECT id, label,
  AI_COMPLETE(model => '{LLM_TOP}',
    prompt => 'This is a Czech movie review from the ČSFD website. Predict how many stars (0–5) the reviewer gave.\nScale:\n'
              || {CSFD_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the star count is exactly right.'
              || '\n\nReview: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'stars': {'type': 'string', 'enum': ['0', '1', '2', '3', '4', '5']}, 'confidence': {'type': 'number'}},
      'required': ['stars', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(500, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:{LLM_B}';
CREATE OR REPLACE TABLE CSFD_LLMB AS
SELECT id, label,
  AI_COMPLETE(model => '{LLM_B}',
    prompt => 'This is a Czech movie review from the ČSFD website. Predict how many stars (0–5) the reviewer gave.\nScale:\n'
              || {CSFD_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the star count is exactly right.'
              || '\n\nReview: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'stars': {'type': 'string', 'enum': ['0', '1', '2', '3', '4', '5']}, 'confidence': {'type': 'number'}},
      'required': ['stars', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:{LLM_C}';
CREATE OR REPLACE TABLE CSFD_LLMC AS
SELECT id, label,
  AI_COMPLETE(model => '{LLM_C}',
    prompt => 'This is a Czech movie review from the ČSFD website. Predict how many stars (0–5) the reviewer gave.\nScale:\n'
              || {CSFD_MENU}
              || '\n\nAlso return "confidence": your probability (0 to 1) that the star count is exactly right.'
              || '\n\nReview: ' || text,
    model_parameters => {'temperature': 0, 'max_tokens': 2048},
    response_format => {'type': 'json', 'schema': {'type': 'object',
      'properties': {'stars': {'type': 'string', 'enum': ['0', '1', '2', '3', '4', '5']}, 'confidence': {'type': 'number'}},
      'required': ['stars', 'confidence'], 'additionalProperties': FALSE}},
    show_details => TRUE, return_error_details => TRUE) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T1:csfd:embed-multilingual-e5-large';
CREATE OR REPLACE TABLE CSFD_EMBED AS
SELECT id, label, 'test' AS split, AI_EMBED('multilingual-e5-large', 'query: ' || LEFT(text, 1500))::ARRAY AS emb
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN})
UNION ALL
SELECT id, label, 'train', AI_EMBED('multilingual-e5-large', 'query: ' || LEFT(text, 1500))::ARRAY
FROM DECISION_LAB.DATA.CSFD_TRAIN;

ALTER SESSION UNSET QUERY_TAG;

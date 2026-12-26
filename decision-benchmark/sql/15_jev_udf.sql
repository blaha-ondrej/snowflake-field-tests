-- =====================================================================
-- Jev called from SQL through External Access + a Python UDF
-- Vectorized UDF, 1 row = 1 HTTP call. Data LEAVES Snowflake, so use public datasets only.
-- The request has the same content as for Decision (same state, questions, criteria).
-- Prerequisite: 02_jev_external_access.sql.
-- Start small: run_sql.py 15_jev_udf.sql --run pilot --only B77_JEVUDF_32, check the share of 429s
-- and _latency_s, then run the whole file.
--
-- UDF settings: max_batch_size 16, 2 threads per batch, 20 s timeout, up to 4 attempts, backoff
-- <= 8 s that respects Retry-After, 150 s batch deadline (a batch has to finish within 180 s).
-- Snowflake runs batches in several processes, so real concurrency = processes x 2.
-- =====================================================================

-- check that Anaconda packages work on this account
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T9:setup:pandas-check';
CREATE OR REPLACE FUNCTION DECISION_LAB.DATA.PANDAS_CHECK()
  RETURNS STRING LANGUAGE PYTHON RUNTIME_VERSION = '3.11'
  PACKAGES = ('pandas', 'requests') HANDLER = 'f'
AS
$$
import pandas, requests
def f():
    return f"pandas {pandas.__version__}, requests {requests.__version__}"
$$;

SELECT DECISION_LAB.DATA.PANDAS_CHECK();

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T9:setup:jev-udf';
CREATE OR REPLACE FUNCTION DECISION_LAB.DATA.JEV_DECIDE(req VARIANT)
  RETURNS VARIANT
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('pandas', 'requests')
  HANDLER = 'decide'
  EXTERNAL_ACCESS_INTEGRATIONS = (DECISION_LAB_JEV_ACCESS)
  SECRETS = ('key' = DECISION_LAB.DATA.JEV_KEY)
AS
$$
import json
import time
from concurrent.futures import ThreadPoolExecutor

import _snowflake
import pandas as pd
import requests
from _snowflake import vectorized

URL = "https://api.typesafe.ai/v1/systemone"
SESSION = requests.Session()
TIMEOUT_S, ATTEMPTS, MAX_BACKOFF_S, BATCH_DEADLINE_S = 20, 4, 8, 150


def _one(req, key, deadline):
    if time.monotonic() > deadline:
        return {"error": "batch_deadline"}
    body = req if isinstance(req, dict) else json.loads(req)
    data = json.dumps(body, sort_keys=True, ensure_ascii=False).encode("utf-8")
    headers = {"Authorization": f"Bearer {key}", "Content-Type": "application/json"}
    status, n429 = None, 0
    for attempt in range(ATTEMPTS):
        if time.monotonic() > deadline:
            return {"error": "batch_deadline", "last_status": status, "n429": n429}
        t0 = time.perf_counter()
        try:
            r = SESSION.post(URL, data=data, headers=headers, timeout=TIMEOUT_S)
            status = r.status_code
        except requests.RequestException as e:
            status = f"exc:{type(e).__name__}"
            time.sleep(min(2 ** attempt, MAX_BACKOFF_S))
            continue
        if r.status_code == 429 or r.status_code >= 500:
            n429 += r.status_code == 429
            try:
                wait = float(r.headers.get("Retry-After", 2 ** attempt))
            except ValueError:
                wait = 2 ** attempt
            time.sleep(min(wait, MAX_BACKOFF_S))
            continue
        try:
            out = r.json()
        except ValueError:
            out = {"error": "non_json", "status": r.status_code, "text": r.text[:300]}
        if not isinstance(out, dict):
            out = {"response": out}
        if not r.ok:
            out = {"error": r.status_code, "body": out}
        out["_latency_s"] = round(time.perf_counter() - t0, 4)
        out["_attempts"] = attempt + 1
        out["_n429"] = n429
        return out
    return {"error": "retries_exhausted", "last_status": status, "n429": n429}


@vectorized(input=pd.DataFrame, max_batch_size=16)
def decide(df):
    key = _snowflake.get_generic_secret_string("key")      # once per batch, not in the threads
    deadline = time.monotonic() + BATCH_DEADLINE_S
    with ThreadPoolExecutor(2) as ex:
        return pd.Series(list(ex.map(lambda r: _one(r, key, deadline), df[0])))
$$;

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T9:b77_32:jev-udf';
CREATE OR REPLACE TABLE B77_JEVUDF_32 AS
SELECT id, label,
  DECISION_LAB.DATA.JEV_DECIDE({
    'model': '{JEV_MODEL}',
    'state': text,
    'questions': {'q1': {
      'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_32_CRITERIA}}}}) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- noise floor Jev vs. Jev (100 rows, separate query)
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T7:b77_32:jev-udf:rep2';
CREATE OR REPLACE TABLE B77_JEVUDF_32_REP2 AS
SELECT id, label,
  DECISION_LAB.DATA.JEV_DECIDE({
    'model': '{JEV_MODEL}',
    'state': text,
    'questions': {'q1': {
      'type': 'choice',
      'instructions': 'Which banking customer-support intent does this customer message express?',
      'criteria': {B77_32_CRITERIA}}}}) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.B77_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(100, {MAXN}));

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T9:csfd:jev-udf';
CREATE OR REPLACE TABLE CSFD_JEVUDF AS
SELECT id, label,
  DECISION_LAB.DATA.JEV_DECIDE({
    'model': '{JEV_MODEL}',
    'state': text,
    'questions': {'q1': {'type': 'score',
      'instructions': 'This is a Czech movie review from the ČSFD website. How many stars (0–5) did the reviewer give the movie?',
      'criteria': {CSFD_LEVELS_EN}}}}) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CSFD_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T9:civil:jev-udf';
CREATE OR REPLACE TABLE CIVIL_JEVUDF AS
SELECT id, label, soft_label,
  DECISION_LAB.DATA.JEV_DECIDE({
    'model': '{JEV_MODEL}',
    'state': text,
    'questions': {'q1': {'type': 'noul', 'instructions': {TOXIC_INSTR}}}}) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= {MAXN});

-- noise floor Jev vs. Jev (100 rows, separate query)
ALTER SESSION SET QUERY_TAG = 'dlab:{RUN}:T7:civil:jev-udf:rep2';
CREATE OR REPLACE TABLE CIVIL_JEVUDF_REP2 AS
SELECT id, label, soft_label,
  DECISION_LAB.DATA.JEV_DECIDE({
    'model': '{JEV_MODEL}',
    'state': text,
    'questions': {'q1': {'type': 'noul', 'instructions': {TOXIC_INSTR}}}}) AS raw
FROM (SELECT * FROM DECISION_LAB.DATA.CIVIL_TEST QUALIFY ROW_NUMBER() OVER (ORDER BY id) <= LEAST(100, {MAXN}));

ALTER SESSION UNSET QUERY_TAG;

-- Postgres side of the benchmark. Run as snowflake_admin on the benchmark instance.
-- Schemas:
--   bench       mirrored (postgres_schemas => ['bench'])
--   bench_nm    NOT mirrored: T3 baseline table, helper functions, logs

-- CDC extension for mirroring (pulls in pg_lake); pg_cron generates the T2 load
CREATE EXTENSION IF NOT EXISTS snowflake_cdc CASCADE;
CREATE EXTENSION IF NOT EXISTS pg_cron;

CREATE SCHEMA IF NOT EXISTS bench;
CREATE SCHEMA IF NOT EXISTS bench_nm;

-- All test tables share one structure (needed by verify.py)
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['bench.events_lat', 'bench.events_bulk', 'bench.events_load',
                           'bench.load_m', 'bench_nm.load_nm'] LOOP
    EXECUTE format($f$CREATE TABLE IF NOT EXISTS %s (
        id         bigserial PRIMARY KEY,
        batch_id   bigint        NOT NULL DEFAULT 0,
        tag        text,
        qty        integer       NOT NULL,
        amount     numeric(12,2) NOT NULL,
        payload    text          NOT NULL,
        created_at timestamptz   NOT NULL DEFAULT clock_timestamp(),
        updated_at timestamptz)$f$, t);
  END LOOP;
END $$;

-- Row generator (~64 B payload)
CREATE OR REPLACE FUNCTION bench_nm.gen_rows(p_table regclass, p_rows int, p_batch bigint, p_tag text DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  EXECUTE format('INSERT INTO %s (batch_id, tag, qty, amount, payload)
                  SELECT $1, $2, 1 + (random()*9)::int, round((random()*1000)::numeric, 2),
                         md5(random()::text) || md5(random()::text)
                  FROM generate_series(1, $3)', p_table)
    USING p_batch, p_tag, p_rows;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

-- T3: server-side load, boxed by TIME (the CDC worker pushes every ~15 s, short runs would miss its
-- work). COMMIT after every tx; timings are collected in arrays and written only at the end, so
-- logging does not affect the measured transactions. CALL it from an autocommit connection.
-- t3_source_impact.py starts the concurrent clients (several connections, same p_run).
CREATE TABLE IF NOT EXISTS bench_nm.load_log (
  run_id text, client int, tx int, started timestamptz, ended timestamptz);

DROP PROCEDURE IF EXISTS bench_nm.run_load(text, regclass, int, int, text);
CREATE OR REPLACE PROCEDURE bench_nm.run_load(p_run text, p_client int, p_table regclass,
                                              p_seconds int, p_rows int, p_op text)
LANGUAGE plpgsql AS $$
DECLARE
  i int := 0; t0 timestamptz; t_end timestamptz; maxid bigint;
  starts timestamptz[] := '{}'; ends timestamptz[] := '{}';
BEGIN
  EXECUTE format('SELECT coalesce(max(id), 1) FROM %s', p_table) INTO maxid;
  COMMIT;
  t_end := clock_timestamp() + make_interval(secs => p_seconds);
  WHILE clock_timestamp() < t_end LOOP
    i := i + 1;
    t0 := clock_timestamp();
    IF p_op = 'insert' THEN
      PERFORM bench_nm.gen_rows(p_table, p_rows, i, p_run);
    ELSE  -- 'update': p_rows random rows
      EXECUTE format('UPDATE %s SET qty = qty + 1, updated_at = clock_timestamp()
                      WHERE id IN (SELECT 1 + floor(random() * $1)::bigint FROM generate_series(1, $2))', p_table)
        USING maxid, p_rows;
    END IF;
    COMMIT;
    starts := starts || t0;
    ends := ends || clock_timestamp();
  END LOOP;
  INSERT INTO bench_nm.load_log
    SELECT p_run, p_client, g, starts[g], ends[g] FROM generate_subscripts(starts, 1) g;
  COMMIT;
END $$;

-- T2: steady load from pg_cron (every 5 s): 100 new rows + an update of 10 random ones.
-- Safety net: after the deadline (set by t2_cost_windows.py) the job unschedules itself,
-- even if the client machine is gone.
CREATE TABLE IF NOT EXISTS bench_nm.t2_deadline (id int PRIMARY KEY DEFAULT 1, deadline timestamptz NOT NULL);
CREATE OR REPLACE FUNCTION bench_nm.t2_tick() RETURNS void LANGUAGE plpgsql AS $$
DECLARE maxid bigint;
BEGIN
  IF coalesce((SELECT deadline FROM bench_nm.t2_deadline WHERE id = 1), '-infinity') < now() THEN
    PERFORM cron.unschedule('bench_t2');
    RETURN;
  END IF;
  PERFORM bench_nm.gen_rows('bench.events_load', 100, extract(epoch FROM now())::bigint, 't2');
  SELECT max(id) INTO maxid FROM bench.events_load;
  UPDATE bench.events_load SET qty = qty + 1, updated_at = clock_timestamp()
   WHERE id IN (SELECT 1 + floor(random() * maxid)::bigint FROM generate_series(1, 10));
END $$;

-- Seed (before creating the mirror, so there is something to snapshot)
SELECT bench_nm.gen_rows('bench.load_m',      100000, 0, 'seed') WHERE NOT EXISTS (SELECT 1 FROM bench.load_m);
SELECT bench_nm.gen_rows('bench_nm.load_nm',  100000, 0, 'seed') WHERE NOT EXISTS (SELECT 1 FROM bench_nm.load_nm);
SELECT bench_nm.gen_rows('bench.events_load',  10000, 0, 'seed') WHERE NOT EXISTS (SELECT 1 FROM bench.events_load);

ANALYZE;
SELECT 'bench.load_m' t, count(*) FROM bench.load_m
UNION ALL SELECT 'bench_nm.load_nm', count(*) FROM bench_nm.load_nm
UNION ALL SELECT 'bench.events_load', count(*) FROM bench.events_load;
SELECT pg_size_pretty(pg_database_size(current_database())) AS db_size,
       current_setting('logical_decoding_work_mem') AS logical_decoding_work_mem,
       current_setting('max_slot_wal_keep_size') AS max_slot_wal_keep_size,
       current_setting('snowflake_cdc.max_publications', true) AS max_publications;

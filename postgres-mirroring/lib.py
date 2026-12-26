"""Shared helpers: Postgres and Snowflake connections, retry, result files, mirror status, consistency checks.

Settings come from a .env file outside the repository (default ~/.config/pg-mirror-bench/.env,
override with PG_MIRROR_BENCH_ENV). See .env.example.
"""
import json
import os
import time
from datetime import datetime, timezone
from pathlib import Path

import psycopg
import snowflake.connector

HERE = Path(__file__).resolve().parent
RESULTS = HERE / "results"
ENV_FILE = Path(os.environ.get("PG_MIRROR_BENCH_ENV", "~/.config/pg-mirror-bench/.env")).expanduser()

MIRROR = "bench_mirror"
TARGET_DB = "BENCH_MIRROR"
PG_INSTANCE = "PG_BENCH"



def _env() -> dict:
    out = {}
    for line in ENV_FILE.read_text().splitlines():
        if line.strip() and not line.lstrip().startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def pg(autocommit: bool = True) -> psycopg.Connection:
    e = _env()
    return psycopg.connect(host=e["PG_HOST"], dbname=e["PG_DB"], sslmode="require",
                           user=e["PG_ADMIN_USER"], password=e["PG_ADMIN_PASSWORD"],
                           autocommit=autocommit, connect_timeout=15)


def sf():
    e = _env()
    conn = snowflake.connector.connect(
        account=e["SF_ACCOUNT"], user=e["SF_USER"], role=e["SF_ROLE"], warehouse=e["SF_WAREHOUSE"],
        private_key_file=str(Path(e["SF_PRIVATE_KEY_FILE"]).expanduser()), client_session_keep_alive=True,
    )
    # the result cache would distort polling
    conn.cursor().execute("ALTER SESSION SET USE_CACHED_RESULT = FALSE")
    return conn


class Conn:
    """Connection wrapper with reconnect: c.run(lambda conn: ...) reconnects and retries on network errors."""

    def __init__(self, factory, name: str, retries: int = 5, wait: float = 20):
        self.factory, self.name, self.retries, self.wait = factory, name, retries, wait
        self.conn = factory()

    def run(self, fn):
        for attempt in range(1, self.retries + 1):
            try:
                return fn(self.conn)
            except (psycopg.OperationalError, psycopg.InterfaceError,
                    snowflake.connector.errors.OperationalError,
                    snowflake.connector.errors.DatabaseError) as e:
                if attempt == self.retries:
                    raise
                print(f"   ! {self.name}: {str(e).splitlines()[0][:120]} – reconnecting in {self.wait} s ({attempt}/{self.retries})")
                time.sleep(self.wait)
                try:
                    self.conn.close()
                except Exception:
                    pass
                try:
                    self.conn = self.factory()
                except Exception as e2:
                    print(f"   ! {self.name}: reconnect failed: {str(e2)[:120]}")


def sf_name(pg_table: str) -> str:
    """bench.events_lat -> BENCH_MIRROR.BENCH.EVENTS_LAT (the mirror upper-cases names)."""
    schema, table = pg_table.split(".")
    return f"{TARGET_DB}.{schema.upper()}.{table.upper()}"


def utcnow() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


class Results:
    """Writes results as JSON lines to results/<test>/<UTC>.jsonl."""

    def __init__(self, test: str, **meta):
        d = RESULTS / test
        d.mkdir(parents=True, exist_ok=True)
        self.path = d / f"{datetime.now(timezone.utc):%Y%m%dT%H%M%SZ}.jsonl"
        self.write(type="meta", test=test, started=utcnow(), **meta)

    def write(self, **rec):
        rec.setdefault("ts", utcnow())
        with self.path.open("a") as f:
            f.write(json.dumps(rec, default=str, ensure_ascii=False) + "\n")


def sf_rows(conn, sql: str, params=None) -> list[dict]:
    cur = conn.cursor(snowflake.connector.DictCursor)
    cur.execute(sql, params)
    return cur.fetchall()


_warned: set = set()


def sf_try(conn, sql: str, default=None):
    """Scalar from Snowflake. Errors (e.g. table not there yet) return default; each distinct error prints once."""
    try:
        return conn.cursor().execute(sql).fetchone()[0]
    except Exception as e:
        msg = str(e).splitlines()[0][:160]
        if msg not in _warned:
            _warned.add(msg)
            print(f"   ! SF: {msg}  [{sql[:80]}]")
        return default


def _json(v):
    if isinstance(v, str) and v[:1] in "[{":
        try:
            return json.loads(v)
        except ValueError:
            return v
    return v


def mirror_status(sfc, mirror: str = MIRROR) -> dict:
    """DESCRIBE_MIRROR: all columns (lowercase) + postgres_status unpacked with the pg_ prefix.
    Derived keys (cdc_flush_lag_s, apply_lag_s, apply_lag_ops, error, recent_apply_ms) follow the
    documentation; a key missing from the output comes back as None."""
    r = sf_rows(sfc, f"CALL SNOWFLAKE.POSTGRES.DESCRIBE_MIRROR('{mirror}')")[0]
    out = {k.lower(): _json(v) for k, v in r.items()}
    ps = out.pop("postgres_status", None) or {}
    if isinstance(ps, dict):
        out.update({f"pg_{k}": v for k, v in ps.items()})
    durations = out.get("recent_query_durations") or []
    out.update(
        error=out.get("error_message"),
        apply_lag_s=out.get("apply_lag_seconds"),
        apply_lag_ops=out.get("apply_lag_operations"),
        cdc_flush_lag_s=out.get("pg_cdc_flush_lag_seconds"),
        slot_lag_bytes=out.get("pg_slot_lag_bytes"),
        recent_apply_ms=[d.get("duration_ms") for d in durations[:10] if isinstance(d, dict)],
    )
    return out


def alter_mirror(sfc, mirror: str = MIRROR, **kw):
    """ALTER_MIRROR with only the given parameters (omitted ones stay unchanged)."""
    def lit(v):
        if isinstance(v, list):
            return "[" + ", ".join(f"'{x}'" for x in v) + "]"
        return f"'{v}'"
    args = ", ".join(f"{k} => {lit(v)}" for k, v in kw.items())
    return sf_rows(sfc, f"CALL SNOWFLAKE.POSTGRES.ALTER_MIRROR(mirror_name => '{mirror}', {args})")


def mirrored_tables(sfc, mirror: str = MIRROR) -> list[dict]:
    """LIST_MIRRORED_TABLES: columns SOURCE_SCHEMA_NAME, SOURCE_TABLE_NAME, STATE (and more)."""
    return sf_rows(sfc, f"CALL SNOWFLAKE.POSTGRES.LIST_MIRRORED_TABLES('{mirror}')")


def table_state(sfc, pg_table: str, mirror: str = MIRROR):
    schema, table = pg_table.split(".")
    for r in mirrored_tables(sfc, mirror):
        if str(r.get("SOURCE_SCHEMA_NAME", "")).lower() == schema and str(r.get("SOURCE_TABLE_NAME", "")).lower() == table:
            return r.get("STATE")
    return None


# ------------------------------------------------------------------ Postgres vs. Snowflake consistency
# count, sum(id), sum(qty), sum(amount), max(updated_at) and a content hash (MD5 -> 32 bit, summed)
AGG_PG = ("SELECT count(*), coalesce(sum(id),0), coalesce(sum(qty),0), coalesce(sum(amount),0), "
          "extract(epoch FROM max(updated_at)), "
          "coalesce(sum(('x' || substr(md5(id::text || '|' || payload || '|' || coalesce(tag, '')), 1, 8))::bit(32)::bigint), 0) "
          "FROM {t}")
AGG_SF = ("SELECT COUNT(*), COALESCE(SUM(ID),0), COALESCE(SUM(QTY),0), COALESCE(SUM(AMOUNT),0), "
          "DATE_PART(EPOCH_SECOND, MAX(UPDATED_AT)), "
          "COALESCE(SUM(TO_NUMBER(SUBSTR(MD5(ID::VARCHAR || '|' || PAYLOAD || '|' || COALESCE(TAG, '')), 1, 8), 'XXXXXXXX')), 0) "
          "FROM {t}")


def aggregates(pgc, sfc, pg_table: str) -> dict:
    p = pgc.execute(AGG_PG.format(t=pg_table)).fetchone()
    out = {"pg": [float(x) if x is not None else None for x in p]}
    for label, t in (("table", sf_name(pg_table)), ("live", sf_name(pg_table) + "$live")):
        cur = sfc.cursor()
        cur.execute(AGG_SF.format(t=t))
        out[label] = [float(x) if x is not None else None for x in cur.fetchone()]
    out["match_table"] = _same(out["pg"], out["table"])
    out["match_live"] = _same(out["pg"], out["live"])
    return out


def _same(a, b) -> bool:
    # compare max(updated_at) in whole seconds (epoch precision differs); the hash (index 5) exactly
    ts_ok = (a[4] is None and b[4] is None) or (a[4] is not None and b[4] is not None and int(a[4]) == int(b[4]))
    return a[:4] == b[:4] and ts_ok and a[5] == b[5]


def wait_match(pgc, sfc, pg_table: str, timeout: float = 900, poll: float = 5) -> tuple[bool, float, dict]:
    """Waits until both the table and $live match Postgres. Returns (ok, seconds, last aggregates)."""
    t0 = time.time()
    while True:
        a = aggregates(pgc, sfc, pg_table)
        if a["match_table"] and a["match_live"]:
            return True, time.time() - t0, a
        if time.time() - t0 > timeout:
            return False, time.time() - t0, a
        time.sleep(poll)


def slot_lags(pgc) -> list[dict]:
    """Logical slots: retained WAL, WAL status and decoding spill statistics."""
    rows = pgc.execute("""
        SELECT s.slot_name, s.active, pg_wal_lsn_diff(pg_current_wal_lsn(), s.confirmed_flush_lsn)::bigint,
               s.wal_status, st.spill_bytes, st.spill_count, st.total_bytes
        FROM pg_replication_slots s LEFT JOIN pg_stat_replication_slots st USING (slot_name)
        WHERE s.slot_type = 'logical'""").fetchall()
    return [dict(zip(("slot", "active", "lag_bytes", "wal_status", "spill_bytes", "spill_count", "total_bytes"), r))
            for r in rows]


def wait_slot_drained(pgc, threshold_bytes: int = 1 << 20, timeout: float = 600, poll: float = 2) -> float | None:
    """Seconds until WAL retained by the slots drops below the threshold (the CDC worker caught up). None = timeout."""
    t0 = time.time()
    while time.time() - t0 < timeout:
        if max((s["lag_bytes"] or 0 for s in slot_lags(pgc)), default=0) <= threshold_bytes:
            return time.time() - t0
        time.sleep(poll)
    return None


def disk_mb(pgc) -> dict:
    """Database size and, if privileges allow, pg_wal size."""
    out = {"db_mb": float(pgc.execute("SELECT pg_database_size(current_database()) / 1048576.0").fetchone()[0])}
    try:
        out["wal_mb"] = float(pgc.execute("SELECT coalesce(sum(size), 0) / 1048576.0 FROM pg_ls_waldir()").fetchone()[0])
    except psycopg.Error:
        out["wal_mb"] = None
    return out


def pct(values: list[float], p: float):
    """Percentile; None = a censored sample (timeout) and counts as +infinity."""
    v = sorted(float("inf") if x is None else x for x in values)
    if not v:
        return None
    k = (len(v) - 1) * p
    f, c = int(k), min(int(k) + 1, len(v) - 1)
    if v[c] == float("inf"):
        return None if v[f] == float("inf") else v[f]
    return v[f] + (v[c] - v[f]) * (k - f)

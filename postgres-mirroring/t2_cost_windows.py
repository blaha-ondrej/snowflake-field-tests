"""T2 Apply cost per refresh interval: 6 windows (3 intervals x idle/load) aligned to full UTC hours.

The load comes from pg_cron inside Postgres (job 'bench_t2', every 5 s bench_nm.t2_tick(): 100 INSERTs +
10 UPDATEs of random rows = worst case for a delete+append apply). Safety nets:
  - bench_nm.t2_deadline: the tick unschedules itself after the window, even if the client dies overnight,
  - every Postgres and Snowflake call retries with reconnect; errors are logged, not raised.
The script switches interval and load and records the exact window boundaries (window_start records in
results/t2/*.jsonl). Evaluate credits the next day from ACCOUNT_USAGE with sql/90_costs.sql.

  python t2_cost_windows.py                                # full run, 6 x 120 min
  python t2_cost_windows.py --window-min 3 --no-align      # dry rehearsal (~20 min)
  python t2_cost_windows.py --dry-run                      # only print the plan
"""
import argparse
import time
from datetime import datetime, timedelta, timezone

from lib import Conn, Results, alter_mirror, mirror_status, mirrored_tables, pg, sf

PLAN = [
    ("W1", "30 seconds", "idle"),
    ("W2", "30 seconds", "load"),
    ("W3", "2 minutes", "idle"),
    ("W4", "2 minutes", "load"),
    ("W5", "10 minutes", "idle"),
    ("W6", "10 minutes", "load"),
]
JOB = "bench_t2"


def set_load(pgc: Conn, until: datetime | None):
    """until=None switches the load off, otherwise on with a deadline."""
    def f(c):
        c.execute("INSERT INTO bench_nm.t2_deadline (id, deadline) VALUES (1, %s) "
                  "ON CONFLICT (id) DO UPDATE SET deadline = EXCLUDED.deadline",
                  (until or datetime(2000, 1, 1, tzinfo=timezone.utc),))
        exists = c.execute("SELECT count(*) FROM cron.job WHERE jobname = %s", (JOB,)).fetchone()[0]
        if until and not exists:
            c.execute("SELECT cron.schedule(%s, '5 seconds', 'SELECT bench_nm.t2_tick()')", (JOB,))
        elif not until and exists:
            c.execute("SELECT cron.unschedule(%s)", (JOB,))
    pgc.run(f)


def safe(res, what, fn):
    try:
        return fn()
    except Exception as e:
        res.write(type="error", what=what, error=str(e)[:300])
        print(f"   ! {what}: {str(e)[:120]}")
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--window-min", type=int, default=120)
    ap.add_argument("--no-align", action="store_true", help="do not align the start to a full hour")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    start = datetime.now(timezone.utc)
    if not a.no_align:
        start = (start + timedelta(hours=1)).replace(minute=0, second=0, microsecond=0)
    for i, (name, interval, load) in enumerate(PLAN):
        ws = start + timedelta(minutes=i * a.window_min)
        print(f"{name}: {ws:%Y-%m-%d %H:%M} – {ws + timedelta(minutes=a.window_min):%H:%M} UTC  {interval:11s} {load}")
    if a.dry_run:
        return

    pgc, sfc = Conn(pg, "PG"), Conn(sf, "SF")
    tables = sfc.run(lambda c: mirrored_tables(c))
    sizes = pgc.run(lambda c: c.execute(
        "SELECT n.nspname || '.' || c.relname, c.reltuples::bigint, pg_total_relation_size(c.oid) / 1048576 "
        "FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace "
        "WHERE n.nspname = 'bench' AND c.relkind = 'r' ORDER BY 1").fetchall())
    res = Results("t2", window_min=a.window_min, plan=PLAN, start=start.isoformat(),
                  mirrored_tables=tables, bench_table_sizes=sizes)
    print(f"-> {res.path}\n   tables in the mirror: {len(tables)}")
    try:
        for i, (name, interval, load) in enumerate(PLAN):
            ws = start + timedelta(minutes=i * a.window_min)
            we = ws + timedelta(minutes=a.window_min)
            # switch 3 min before the window, so ~2.5 % of each window still carries the previous setting
            prep = ws - timedelta(minutes=3) if i else ws
            while datetime.now(timezone.utc) < prep:
                time.sleep(10)
            safe(res, "alter_mirror", lambda: sfc.run(lambda c: alter_mirror(c, refresh_interval=interval)))
            safe(res, "set_load", lambda: set_load(pgc, we if load == "load" else None))
            rows0 = safe(res, "count", lambda: pgc.run(lambda c: c.execute("SELECT count(*) FROM bench.events_load").fetchone()[0]))
            while datetime.now(timezone.utc) < ws:
                time.sleep(5)
            res.write(type="window_start", name=name, interval=interval, load=load, ws=ws.isoformat(),
                      we=we.isoformat(), mirror=safe(res, "status", lambda: sfc.run(mirror_status)))
            print(f"[{datetime.now(timezone.utc):%H:%M}] {name} start ({interval}, {load})")
            while datetime.now(timezone.utc) < we:
                left = (we - datetime.now(timezone.utc)).total_seconds()
                time.sleep(1800 if left > 1900 else max(5, min(30, left)))
                if left > 60:
                    res.write(type="status", name=name, **(safe(res, "status", lambda: sfc.run(mirror_status)) or {}))
            rows1 = safe(res, "count", lambda: pgc.run(lambda c: c.execute("SELECT count(*) FROM bench.events_load").fetchone()[0]))
            res.write(type="window_end", name=name,
                      rows_added=(rows1 - rows0) if rows0 is not None and rows1 is not None else None,
                      mirror=safe(res, "status", lambda: sfc.run(mirror_status)))
    finally:
        safe(res, "set_load_off", lambda: set_load(pgc, None))
        safe(res, "alter_back", lambda: sfc.run(lambda c: alter_mirror(c, refresh_interval="30 seconds")))
        res.write(type="end")
        print("done, load off, interval back to 30 s (check `cron.job` and mirror_ctl.py status)")


if __name__ == "__main__":
    main()

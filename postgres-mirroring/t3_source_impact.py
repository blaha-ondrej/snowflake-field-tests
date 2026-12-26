"""T3 Impact of mirroring on the source database (transactions per second).

Three situations:
  1. baseline WITHOUT mirroring: run before CREATE_MIRROR (--no-mirror). No slot, no walsender.
  2. mirror exists, writes go to a table outside it (bench_nm.load_nm): WAL is decoded, rows are not published.
  3. mirror exists, writes go to a mirrored table (bench.load_m).

The load runs server-side (procedure bench_nm.run_load) and is time-boxed (default 120 s = ~8 CDC push
cycles). ABBA order, 4 repetitions. The *c profiles use 4 concurrent clients, which saturates 1 vCPU.
After writes to the mirrored table the script measures how long the slot takes to drain and when
Snowflake matches Postgres again.

  python t3_source_impact.py --no-mirror --reps 2                  # baseline, before CREATE_MIRROR (~1 h)
  python t3_source_impact.py                                       # with the mirror
  python t3_source_impact.py --profiles P1 --reps 1 --seconds 20   # rehearsal
"""
import argparse
import threading
import time
import uuid

from lib import Results, mirror_status, pg, sf, slot_lags, wait_match, wait_slot_drained

PROFILES = {  # clients, rows/tx, operation
    "P1": (1, 1, "insert"),
    "P1c": (4, 1, "insert"),
    "P2": (1, 100, "insert"),
    "P3": (1, 1, "update"),
    "P3c": (4, 1, "update"),
    "P4": (1, 10000, "insert"),
}
TABLES = {"mirror": "bench.load_m", "no_mirror": "bench_nm.load_nm"}


def run(table, clients, seconds, rows, op):
    run_id = f"t3-{uuid.uuid4().hex[:8]}"
    ctl = pg()
    lsn0 = ctl.execute("SELECT pg_current_wal_lsn()").fetchone()[0]
    errors = []

    def worker(i):
        try:
            with pg() as c:
                c.execute("CALL bench_nm.run_load(%s, %s, %s::regclass, %s, %s, %s)", (run_id, i, table, seconds, rows, op))
        except Exception as e:
            errors.append(str(e)[:200])

    t0 = time.time()
    th = [threading.Thread(target=worker, args=(i,)) for i in range(clients)]
    for t in th:
        t.start()
    for t in th:
        t.join()
    wall = time.time() - t0
    wal = ctl.execute("SELECT pg_wal_lsn_diff(pg_current_wal_lsn(), %s)::bigint", (lsn0,)).fetchone()[0]
    s = ctl.execute("""
        SELECT count(*), extract(epoch FROM max(ended) - min(started)),
               percentile_cont(.5)  WITHIN GROUP (ORDER BY extract(epoch FROM ended - started) * 1000),
               percentile_cont(.95) WITHIN GROUP (ORDER BY extract(epoch FROM ended - started) * 1000),
               avg(extract(epoch FROM ended - started) * 1000)
        FROM bench_nm.load_log WHERE run_id = %s""", (run_id,)).fetchone()
    ctl.close()
    n, dur = s[0], float(s[1] or wall)
    return {"run_id": run_id, "clients": clients, "tx": n, "rows_per_tx": rows, "op": op,
            "wall_s": round(wall, 2), "dur_s": round(dur, 2), "tps": round(n / dur, 1),
            "rows_per_s": round(n * rows / dur, 1), "p50_ms": round(s[2], 3), "p95_ms": round(s[3], 3),
            "avg_ms": round(float(s[4]), 3), "wal_bytes": wal, "errors": errors}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--profiles", nargs="+", default=list(PROFILES))
    ap.add_argument("--reps", type=int, default=4)
    ap.add_argument("--seconds", type=int, default=120)
    ap.add_argument("--pause", type=float, default=30)
    ap.add_argument("--no-mirror", action="store_true", help="baseline before CREATE_MIRROR (Postgres only)")
    ap.add_argument("--label", default="standard_m")
    a = ap.parse_args()

    pgc = pg()
    sfc = None if a.no_mirror else sf()
    if a.no_mirror and slot_lags(pgc):
        raise SystemExit("a logical slot already exists, a baseline without mirroring is no longer possible")
    situation = "no_mirror_exists" if a.no_mirror else "mirror_exists"
    res = Results("t3", label=a.label, situation=situation, profiles={p: PROFILES[p] for p in a.profiles},
                  reps=a.reps, seconds=a.seconds, mirror=None if a.no_mirror else mirror_status(sfc))
    print(f"-> {res.path}  ({situation})")
    for p in a.profiles:
        clients, rows, op = PROFILES[p]
        for rep in range(1, a.reps + 1):
            order = ["mirror", "no_mirror"] if rep in (1, 4) else ["no_mirror", "mirror"]   # ABBA
            for kind in order:
                r = run(TABLES[kind], clients, a.seconds, rows, op)
                r.update(profile=p, rep=rep, kind=kind, situation=situation, slots=slot_lags(pgc))
                if kind == "mirror" and not a.no_mirror:
                    drained = wait_slot_drained(pgc)
                    ok, catchup, _ = wait_match(pgc, sfc, TABLES["mirror"], timeout=900)
                    r.update(slot_drained_s=round(drained, 1) if drained is not None else None,
                             catchup_ok=ok, catchup_s=round(catchup, 1), mirror_after=mirror_status(sfc))
                res.write(type="run", **r)
                print(f"   {p:4s} rep{rep} {kind:9s} tps={r['tps']:9.1f} p50={r['p50_ms']:7.3f} ms "
                      f"p95={r['p95_ms']:7.3f} ms wal={r['wal_bytes'] / 1e6:7.1f} MB"
                      + (f" slot→0 {r.get('slot_drained_s')} s, SF {r.get('catchup_s')} s" if "catchup_s" in r else "")
                      + (f"  ERRORS: {r['errors']}" if r["errors"] else ""))
                time.sleep(a.pause)
    res.write(type="end")


if __name__ == "__main__":
    main()

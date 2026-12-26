"""T1 Commit -> Snowflake latency as a distribution.

Commits arrive at random gaps, so they land at random phases of the ~15 s push cycle, the 30 s
$live refresh and the apply runs. All pending batches are polled concurrently, each source with its
own query. The query duration is stored with every latency = measurement resolution (visibility lies
between the start of the previous query and this one). According to the docs $live is not
transactional, so both the first appearance (c > 0) and completeness (c >= rows) are recorded.
Mirror status is read in a separate thread and does not block the loop.

  python t1_latency.py --label 30s --samples 40 --rows 100
  python t1_latency.py --label 10min --samples 60 --rows 100
  python t1_latency.py --label 30s-1row --samples 10 --rows 1
  python t1_latency.py --label 30s-100k --samples 10 --rows 100000 --gap 60 90

The refresh interval is set separately (mirror_ctl.py interval '2 minutes').
"""
import argparse
import random
import threading
import time

from lib import Results, mirror_status, pct, pg, sf, sf_name, sf_try


class StatusThread(threading.Thread):
    def __init__(self, res, every=30):
        super().__init__(daemon=True)
        self.res, self.every, self.stop = res, every, False

    def run(self):
        conn = sf()
        while not self.stop:
            try:
                self.res.write(type="status", **mirror_status(conn))
            except Exception as e:
                self.res.write(type="status_error", error=str(e)[:300])
            time.sleep(self.every)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", required=True, help="e.g. 30s / 2min / 10min")
    ap.add_argument("--samples", type=int, default=40)
    ap.add_argument("--rows", type=int, default=100)
    ap.add_argument("--gap", type=float, nargs=2, default=(15, 60), help="min max gap between commits [s]")
    ap.add_argument("--poll", type=float, default=1.0)
    ap.add_argument("--timeout", type=float, default=900)
    ap.add_argument("--table", default="bench.events_lat")
    a = ap.parse_args()

    pgc, sfc = pg(), sf()
    status = mirror_status(sfc)
    res = Results("t1", label=a.label, samples=a.samples, rows=a.rows, gap=a.gap, poll=a.poll,
                  table=a.table, mirror=status)
    print(f"-> {res.path}\n   mirror: {status.get('status')} interval={status.get('refresh_interval')}")
    t = sf_name(a.table)
    srcs = {"live": f"{t}$live", "table": t, "changes": f"{t}$changes"}

    # warm-up: wake the warehouse and check that all three objects exist
    for k, v in srcs.items():
        if sf_try(sfc, f"SELECT COUNT(*) FROM {v} WHERE 1 = 0") is None:
            raise SystemExit(f"{k}: cannot read {v}, check the mirror")
    st = StatusThread(res)
    st.start()

    pending: dict[int, dict] = {}
    issued, next_commit, done = 0, time.time(), []
    while issued < a.samples or pending:
        now = time.time()
        if issued < a.samples and now >= next_commit:
            batch = int(now * 1000)
            t0 = time.time()
            pgc.execute("SELECT bench_nm.gen_rows(%s::regclass, %s, %s, 't1')", (a.table, a.rows, batch))
            t_commit = time.time()
            pending[batch] = {"batch": batch, "rows": a.rows, "commit_s": round(t_commit - t0, 3), "t_commit": t_commit}
            issued += 1
            next_commit = t_commit + random.uniform(*a.gap)
            print(f"   commit #{issued} batch={batch} ({pending[batch]['commit_s']} s)")

        if pending:
            ids = ",".join(str(b) for b in pending)
            for k, v in srcs.items():
                if all(f"lat_{k}" in r for r in pending.values()):
                    continue
                q0 = time.time()
                rows = sfc.cursor().execute(
                    f"SELECT BATCH_ID, COUNT(*) FROM {v} WHERE BATCH_ID IN ({ids}) GROUP BY BATCH_ID").fetchall()
                qdur = time.time() - q0
                for b, c in rows:
                    rec = pending.get(b)
                    if not rec:
                        continue
                    if k == "live" and c > 0 and "lat_live_first" not in rec:
                        rec["lat_live_first"] = round(q0 - rec["t_commit"], 2)
                    if c >= rec["rows"] and f"lat_{k}" not in rec:
                        rec[f"lat_{k}"] = round(q0 - rec["t_commit"], 2)
                        rec[f"res_{k}"] = round(qdur + a.poll, 2)   # resolution of this measurement
            for b in list(pending):
                rec = pending[b]
                complete = all(f"lat_{k}" in rec for k in srcs)
                if complete or time.time() - rec["t_commit"] > a.timeout:
                    rec["timeout"] = not complete
                    # commit time according to Postgres (from $changes) vs. the client clock = clock offset check
                    ct = sf_try(sfc, f"SELECT DATE_PART(EPOCH_MILLISECOND, MIN(_COMMIT_TIME)) / 1000 "
                                     f"FROM {srcs['changes']} WHERE BATCH_ID = {b}")
                    rec["pg_commit_epoch"] = float(ct) if ct is not None else None
                    rec["clock_offset_s"] = round(rec["t_commit"] - float(ct), 3) if ct is not None else None
                    res.write(type="sample", **rec)
                    done.append(rec)
                    print(f"   ✓ batch={b} live={rec.get('lat_live')} (first {rec.get('lat_live_first')}) "
                          f"table={rec.get('lat_table')} changes={rec.get('lat_changes')} "
                          f"±{rec.get('res_live')} s{' TIMEOUT' if not complete else ''}")
                    del pending[b]
        time.sleep(a.poll)

    st.stop = True
    for k in ("live", "table", "changes"):
        v = [r.get(f"lat_{k}") for r in done]
        print(f"{k:8s} p50={pct(v, .5)} p90={pct(v, .9)} timeouts={sum(x is None for x in v)}")
    res.write(type="end")


if __name__ == "__main__":
    main()

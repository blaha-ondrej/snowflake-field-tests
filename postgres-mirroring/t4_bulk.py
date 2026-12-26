"""T4 Bulk changes: INSERT / UPDATE / DELETE in one transaction, compared with a batched load.

For each step: commit time, time until the change is visible in $live and in the table, peak slot lag,
wal_status, decoding spill (pg_stat_replication_slots), database + pg_wal size (sampled every 5 s in a
separate thread) and apply durations. A disk guard (70 % of 50 GB) also runs during the step.

Steps:  ins:<rows>                 one transaction
        insb:<rows>:<rows per tx>  the same in batches
        upd:<percent of table>     UPDATE in one transaction
        del:<rows>                 DELETE in one transaction

  python t4_bulk.py
  python t4_bulk.py --steps ins:10000 insb:20000:5000 upd:10 del:5000      # rehearsal
"""
import argparse
import threading
import time

from lib import Results, disk_mb, mirror_status, pg, sf, sf_name, sf_try, slot_lags, wait_match

TABLE = "bench.events_bulk"
DISK_LIMIT_MB = 35000  # 70 % of 50 GB (DB + pg_wal)


class Sampler(threading.Thread):
    def __init__(self):
        super().__init__(daemon=True)
        self.conn, self.stop, self.samples = pg(), False, []
        self.peak_lag = self.peak_spill = 0
        self.wal_status, self.disk_alarm = set(), False

    def run(self):
        while not self.stop:
            lags, d = slot_lags(self.conn), disk_mb(self.conn)
            lag = max((s["lag_bytes"] or 0 for s in lags), default=0)
            spill = max((s["spill_bytes"] or 0 for s in lags), default=0)
            self.peak_lag, self.peak_spill = max(self.peak_lag, lag), max(self.peak_spill, spill)
            self.wal_status |= {s["wal_status"] for s in lags}
            self.disk_alarm |= d["db_mb"] + (d["wal_mb"] or 0) > DISK_LIMIT_MB
            self.samples.append((round(time.time(), 1), lag, d["db_mb"], d["wal_mb"]))
            time.sleep(5)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--steps", nargs="+",
                    default=["ins:100000", "ins:1000000", "ins:5000000", "insb:5000000:100000", "upd:10", "del:2000000"])
    ap.add_argument("--timeout", type=float, default=1800)
    a = ap.parse_args()

    pgc, sfc = pg(), sf()
    t = sf_name(TABLE)
    res = Results("t4", steps=a.steps, mirror=mirror_status(sfc))
    print(f"-> {res.path}")

    for i, step in enumerate(a.steps, 1):
        kind, *nums = step.split(":")
        n = int(nums[0])
        d0 = disk_mb(pgc)
        if d0["db_mb"] + (d0["wal_mb"] or 0) > DISK_LIMIT_MB:
            print(f"STOP: disk {d0}")
            res.write(type="abort", reason="disk", **d0)
            break
        sampler = Sampler()
        sampler.start()
        tag = f"t4-{i}-{int(time.time())}"
        t0 = time.time()
        if kind in ("ins", "insb"):
            per_tx = int(nums[1]) if kind == "insb" else n
            affected, txs = 0, 0
            while affected < n and not sampler.disk_alarm:
                affected += pgc.execute("SELECT bench_nm.gen_rows(%s::regclass, %s, %s, %s)",
                                        (TABLE, min(per_tx, n - affected), i, tag)).fetchone()[0]
                txs += 1
            check = {"live": f"SELECT COUNT(*) >= {affected} FROM {t}$live WHERE TAG = '{tag}'",
                     "table": f"SELECT COUNT(*) >= {affected} FROM {t} WHERE TAG = '{tag}'"}
        elif kind == "upd":
            txs = 1
            affected = pgc.execute(f"UPDATE {TABLE} SET tag = %s, qty = qty + 1, updated_at = clock_timestamp() "
                                   f"WHERE id %% 100 < %s", (tag, n)).rowcount
            check = {"live": f"SELECT COUNT(*) >= {affected} FROM {t}$live WHERE TAG = '{tag}'",
                     "table": f"SELECT COUNT(*) >= {affected} FROM {t} WHERE TAG = '{tag}'"}
        else:  # del
            txs = 1
            affected = pgc.execute(f"DELETE FROM {TABLE} WHERE id IN (SELECT id FROM {TABLE} ORDER BY id LIMIT %s)",
                                   (n,)).rowcount
            remaining = pgc.execute(f"SELECT count(*) FROM {TABLE}").fetchone()[0]
            check = {"live": f"SELECT COUNT(*) = {remaining} FROM {t}$live",
                     "table": f"SELECT COUNT(*) = {remaining} FROM {t}"}
        commit_s = time.time() - t0
        t_commit = time.time()
        print(f"   {step}: {affected:,} rows in {txs} tx, write {commit_s:.1f} s".replace(",", " "))

        seen = {}
        while len(seen) < 2 and time.time() - t_commit < a.timeout and not sampler.disk_alarm:
            for k, sql in check.items():
                if k not in seen and sf_try(sfc, sql):
                    seen[k] = round(time.time() - t_commit, 1)
            time.sleep(2)
        ok, _, agg = wait_match(pgc, sfc, TABLE, timeout=300)
        sampler.stop = True
        sampler.join(timeout=10)
        rec = {"step": step, "kind": kind, "affected": affected, "txs": txs, "write_s": round(commit_s, 2),
               "lat_live": seen.get("live"), "lat_table": seen.get("table"), "verify_ok": ok,
               "peak_slot_lag_mb": round(sampler.peak_lag / 1048576, 1),
               "peak_spill_mb": round(sampler.peak_spill / 1048576, 1), "wal_status": sorted(map(str, sampler.wal_status)),
               "disk_alarm": sampler.disk_alarm, "samples": sampler.samples,
               "disk_before": d0, "disk_after": disk_mb(pgc), "mirror": mirror_status(sfc), "agg": agg}
        res.write(type="step", **rec)
        print(f"     live={rec['lat_live']} s table={rec['lat_table']} s slot lag≤{rec['peak_slot_lag_mb']} MB "
              f"spill≤{rec['peak_spill_mb']} MB wal_status={rec['wal_status']} apply={rec['mirror']['recent_apply_ms'][:3]} ms "
              f"verify={'OK' if ok else 'DIFF'}")
        if sampler.disk_alarm or any(s in ("lost", "unreserved") for s in rec["wal_status"]):
            print("STOP: disk or wal_status limit reached, check before continuing")
            break
        time.sleep(30)
    res.write(type="end")


if __name__ == "__main__":
    main()

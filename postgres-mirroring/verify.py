"""Consistency check, Postgres vs. Snowflake (table and $live): count, sum(id), sum(qty), sum(amount),
max(updated_at) and a content hash (MD5 of id|payload|tag, sum of 32-bit prefixes).

  python verify.py                                  # all bench tables in the mirror
  python verify.py bench.events_bulk --wait 600     # wait for the mirror to catch up
"""
import argparse

from lib import Results, aggregates, mirror_status, pg, sf, wait_match

DEFAULT = ["bench.events_lat", "bench.events_bulk", "bench.events_load", "bench.load_m"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tables", nargs="*", default=DEFAULT)
    ap.add_argument("--wait", type=float, default=0, help="max seconds to wait for a match")
    a = ap.parse_args()
    pgc, sfc = pg(), sf()
    res = Results("verify", tables=a.tables, mirror=mirror_status(sfc))
    all_ok = True
    for t in a.tables:
        if a.wait:
            ok, s, agg = wait_match(pgc, sfc, t, timeout=a.wait)
        else:
            agg, s = aggregates(pgc, sfc, t), 0
            ok = agg["match_table"] and agg["match_live"]
        all_ok &= ok
        res.write(type="verify", pg_table=t, ok=ok, wait_s=round(s, 1), **agg)
        print(f"{'OK     ' if ok else 'DIFF   '} {t:22s} PG={agg['pg'][:2]} SF={agg['table'][:2]} live={agg['live'][:2]}")
    raise SystemExit(0 if all_ok else 1)


if __name__ == "__main__":
    main()

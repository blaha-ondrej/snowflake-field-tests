"""Mirror control from the command line; every call is also written to results/ops.

  python mirror_ctl.py status [--watch 10]
  python mirror_ctl.py interval '2 minutes'
  python mirror_ctl.py suspend | resume | restart
  python mirror_ctl.py tables
  python mirror_ctl.py remove 'bench.events_bulk'
"""
import argparse
import json
import time

from lib import MIRROR, Results, alter_mirror, mirror_status, mirrored_tables, sf, sf_rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["status", "interval", "suspend", "resume", "restart", "tables", "remove"])
    ap.add_argument("value", nargs="?")
    ap.add_argument("--mirror", default=MIRROR)
    ap.add_argument("--watch", type=float, default=0, help="repeat status every N s (Ctrl+C to stop)")
    a = ap.parse_args()
    sfc = sf()
    res = Results("ops", cmd=a.cmd, value=a.value, mirror_name=a.mirror)
    t0 = time.time()
    if a.cmd == "interval":
        out = alter_mirror(sfc, a.mirror, refresh_interval=a.value)
    elif a.cmd in ("suspend", "resume", "restart"):
        out = sf_rows(sfc, f"CALL SNOWFLAKE.POSTGRES.{a.cmd.upper()}_MIRROR('{a.mirror}')")
    elif a.cmd == "remove":
        out = alter_mirror(sfc, a.mirror, remove_tables=a.value.split(","))
    elif a.cmd == "tables":
        out = mirrored_tables(sfc, a.mirror)
    else:
        out = None
    if out is not None:
        res.write(type="call", s=round(time.time() - t0, 2), out=out)
        print(json.dumps(out, default=str, ensure_ascii=False, indent=1))
    while True:
        st = mirror_status(sfc, a.mirror)
        res.write(type="status", s=round(time.time() - t0, 1), **st)
        print(f"{time.time() - t0:7.1f} s  {str(st.get('status')):10s} interval={st.get('refresh_interval')} "
              f"cdc_lag={st.get('cdc_flush_lag_s')} s apply_lag={st.get('apply_lag_s')} s ops={st.get('apply_lag_ops')} "
              f"slot={st.get('slot_lag_bytes')} B err={st.get('error') or '-'}")
        if not a.watch:
            break
        time.sleep(a.watch)


if __name__ == "__main__":
    main()

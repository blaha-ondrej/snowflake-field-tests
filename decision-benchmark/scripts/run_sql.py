"""Runs a SQL file with the templates filled in.

  python run_sql.py ../sql/01_setup.sql --run setup             # no USE SCHEMA (schemas do not exist yet)
  python run_sql.py ../sql/10_choice_b77.sql --run pilot        # 100 rows per dataset, schema PILOT
  python run_sql.py ../sql/10_choice_b77.sql --run main         # full samples, schema MAIN
  python run_sql.py ../sql/10_choice_b77.sql --run pilot --dry  # only print the rendered SQL
  --only B77_DECISION_32   runs only the blocks whose SQL contains the text

Every statement is logged to results/<run>/_queries.jsonl (query_id, tag, table, time, error).
"""
import argparse
import json
import re
import sys
import time
from datetime import datetime, timezone

sys.path.insert(0, __import__('os').path.dirname(__file__))
from lib import RESULTS, connect, render

MAXN = {"setup": 0, "pilot": 100, "main": 100000}


def split_statements(sql: str):
    """Statements separated by ';' at the end of a line (also with a comment after it)."""
    parts, buf = [], []
    for line in sql.splitlines():
        buf.append(line)
        code = re.sub(r"\s--[^']*$", "", line).rstrip()      # strip the comment after the code
        if code.endswith(";") and not line.lstrip().startswith("--"):
            stmt = "\n".join(buf).strip()
            if re.sub(r"--.*", "", stmt).strip(" ;\n"):
                parts.append(stmt)
            buf = []
    rest = re.sub(r"--.*", "", "\n".join(buf)).strip()
    if rest:
        raise ValueError(f"Statement without a closing ';' at the end of the file: {rest[:80]}")
    return parts


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("--run", choices=MAXN, required=True)
    ap.add_argument("--dry", action="store_true")
    ap.add_argument("--only")
    ap.add_argument("--skip", help="skips blocks whose SQL contains the text (e.g. B77_LLMTOP_32)")
    ap.add_argument("--show", action="store_true", help="prints the first result rows")
    a = ap.parse_args()

    sql = render(open(a.file, encoding="utf-8").read(), a.run, MAXN[a.run])
    stmts = split_statements(sql)
    if a.only:
        keep = []
        for s in stmts:
            body = re.sub(r"--[^\n]*", "", s).strip().upper()
            if body.startswith(("ALTER SESSION", "USE ")):
                keep.append(s)
            elif a.only.upper() in s.upper():
                keep.append(s)
        stmts = keep
    if a.skip:
        stmts = [s for s in stmts if a.skip.upper() not in s.upper()
                 or re.sub(r"--[^\n]*", "", s).strip().upper().startswith(("ALTER SESSION", "USE "))]
    if a.dry:
        print("\n\n".join(stmts))
        return 0

    out = RESULTS / a.run
    out.mkdir(parents=True, exist_ok=True)
    log = open(out / "_queries.jsonl", "a", encoding="utf-8")
    con = connect()
    cur = con.cursor()
    if a.run != "setup":
        try:
            cur.execute(f"USE SCHEMA DECISION_LAB.{a.run.upper()}")
        except Exception as e:  # noqa: BLE001
            sys.exit(f"Schema DECISION_LAB.{a.run.upper()} does not exist, run 01_setup.sql --run setup first ({e})")
    tag = None
    for s in stmts:
        head = re.sub(r"\s+", " ", re.sub(r"--[^\n]*", "", s)).strip()[:110]
        t0 = time.time()
        rec = {"file": a.file, "run": a.run, "ts": datetime.now(timezone.utc).isoformat(), "sql_head": head}
        if head.upper().startswith("ALTER SESSION SET QUERY_TAG"):
            tag = head.split("=", 1)[1].strip(" ';")
        m = re.match(r"CREATE OR REPLACE TABLE (\w+)", head, re.I)
        if m:
            rec.update(table=m.group(1).upper(), tag=tag)
        try:
            cur.execute(s)
            rec.update(query_id=cur.sfqid, wall_s=round(time.time() - t0, 2))
            if a.show and cur.description:
                cols = [d[0] for d in cur.description]
                for row in cur.fetchmany(3):
                    print("    ", {c: (str(v)[:300] if v is not None else None) for c, v in zip(cols, row)
                                    if c.lower() in ("key", "value") or len(cols) <= 3})
            print(f"OK  {rec['wall_s']:>8.1f}s  {head}")
        except Exception as e:  # noqa: BLE001 - log it and continue with the next block
            rec.update(error=str(e)[:500], wall_s=round(time.time() - t0, 2))
            print(f"ERR {rec['wall_s']:>8.1f}s  {head}\n     {e}", file=sys.stderr)
        log.write(json.dumps(rec, ensure_ascii=False) + "\n"); log.flush()
    con.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())

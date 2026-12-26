"""Loads the prepared samples from ../data into DECISION_LAB.DATA (write_pandas).

  python load_data.py
"""
import sys

import pandas as pd
from snowflake.connector.pandas_tools import write_pandas

sys.path.insert(0, __import__('os').path.dirname(__file__))
from lib import DATA, connect

TABLES = {
    "B77_TEST": "b77_test.csv", "B77_TRAIN": "b77_train.csv", "B77_LABELS": "b77_labels.csv",
    "CSFD_TEST": "csfd_test.csv", "CSFD_TRAIN": "csfd_train.csv",
    "CIVIL_TEST": "civil_test.csv", "CIVIL_TRAIN": "civil_train.csv",
    "B77A_TEST": "b77all_test.csv", "B77A_TRAIN": "b77all_train.csv", "B77A_LABELS": "b77all_labels.csv",
}
ONLY = set(sys.argv[1:])   # optional subset: load_data.py B77A_TEST B77A_TRAIN B77A_LABELS


def main():
    con = connect()
    con.cursor().execute("USE SCHEMA DECISION_LAB.DATA")
    for table, f in TABLES.items():
        if ONLY and table not in ONLY:
            continue
        p = DATA / f
        if not p.exists():
            print(f"skip {table} ({f} is missing)"); continue
        df = pd.read_csv(p)
        df.columns = [c.upper() for c in df.columns]
        if "LABEL" in df.columns:
            df["LABEL"] = df["LABEL"].astype(str)
        ok, _, n, _ = write_pandas(con, df, table, auto_create_table=True, overwrite=True, quote_identifiers=False)
        print(f"{table}: {n} rows ({'OK' if ok else 'ERROR'})")
    con.close()


if __name__ == "__main__":
    sys.exit(main())

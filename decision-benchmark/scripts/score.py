"""Scores the BANKING77 runs: accuracy, 95 % bootstrap CI and coverage at a target accuracy.

  python score.py --run main                    # downloads the result tables, then scores them
  python score.py --run main --raw <directory>  # scores parquet files downloaded earlier

Rules, fixed before the run:
  * the unit is every test row; an error or NULL counts as a wrong answer,
  * the threshold is picked on a random 30 % of the rows and evaluated on the other 70 %,
  * probability: Decision and Jev = the highest value in `probabilities` (not the `confidence` field),
    LLMs = self-reported confidence, embeddings = predict_proba of the logistic regression.
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from sklearn.linear_model import LogisticRegression

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lib import RESULTS, SEED, connect

METHODS = ["DECISION", "JEVUDF", "AICLASSIFY", "LLMA", "LLMB", "LLMC", "LLMTOP"]
SETS = {"32 intents": ("B77_{}_32", "B77_EMBED"), "77 intents": ("B77A_{}_77", "B77A_EMBED")}
BOOTSTRAP = 2000


def obj(v):
    return json.loads(v) if isinstance(v, str) else v


def parse(raw):
    """One raw answer -> (predicted label, probability). Handles all response shapes in the benchmark."""
    try:
        o = obj(raw)
        if isinstance(o, dict) and "value" in o:                # return_error_details => TRUE
            o = obj(o["value"])
        if o.get("structured_output"):                          # show_details => TRUE
            o = obj(o["structured_output"][0]["raw_message"])
        if "answers" in o:                                      # Decision, Jev
            a = o["answers"]["q1"]
            return a["choice"], max(a["probabilities"].values())
        if "labels" in o:                                       # AI_CLASSIFY
            return o["labels"][0], np.nan
        return o["label"], float(np.clip(o["confidence"], 0, 1))   # LLM
    except (KeyError, IndexError, TypeError, ValueError, AttributeError):
        return None, np.nan


def logreg(emb):
    emb = emb.assign(vec=emb.emb.map(lambda v: np.asarray(obj(v), float)))
    tr, te = emb[emb.split == "train"], emb[emb.split == "test"]
    clf = LogisticRegression(max_iter=3000, C=4.0).fit(np.stack(tr.vec), tr.label.astype(str))
    p = clf.predict_proba(np.stack(te.vec))
    return pd.DataFrame({"id": te.id.values, "label": te.label.values,
                         "pred": clf.classes_[p.argmax(1)], "conf": p.max(1)})


def coverage(f, target):
    """Threshold from the calibration rows -> (coverage, accuracy) on the remaining rows."""
    if f.conf.isna().all():
        return np.nan, np.nan
    ids = sorted(f.id)
    cal_ids = set(np.random.default_rng(SEED).choice(ids, size=int(len(ids) * 0.3), replace=False))
    conf, cal = f.conf.fillna(-1), f.id.isin(cal_ids)
    c = pd.DataFrame({"conf": conf[cal], "ok": f.ok[cal]}).sort_values("conf", ascending=False, kind="stable")
    acc = c.ok.expanding().mean()
    last = c.conf.ne(c.conf.shift(-1))                          # cut only between distinct values
    hits = c.conf[(acc >= target) & last]
    if hits.empty:
        return 0.0, np.nan
    auto = conf[~cal] >= hits.iloc[-1]
    return auto.mean(), f.ok[~cal][auto].mean()


def score(f, target):
    f = f.assign(ok=(f.pred.astype(str) == f.label.astype(str)) & f.pred.notna())
    ok = f.ok.to_numpy(float)
    idx = np.random.default_rng(SEED).integers(0, len(ok), (BOOTSTRAP, len(ok)))
    lo, hi = np.percentile(ok[idx].mean(1), [2.5, 97.5])
    cov, acc = coverage(f, target)
    return {"n": len(f), "errors": int(f.pred.isna().sum()), "accuracy": ok.mean(), "ci_low": lo, "ci_high": hi,
            "coverage": cov, "accuracy_when_automated": acc}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", default="main", choices=["pilot", "main"])
    ap.add_argument("--raw", type=Path, help="directory with parquet files instead of a download")
    ap.add_argument("--target", type=float, default=0.95)
    ap.add_argument("--no-embeddings", action="store_true", help="skip the supervised baseline (slowest part)")
    a = ap.parse_args()

    con = None if a.raw else connect()

    def table(name):
        if a.raw:
            p = a.raw / f"{name}.parquet"
            df = pd.read_parquet(p) if p.exists() else None
        else:
            cur = con.cursor()
            if not cur.execute(f"SHOW TABLES LIKE '{name}' IN SCHEMA DECISION_LAB.{a.run.upper()}").fetchall():
                return None
            df = cur.execute(f"SELECT * FROM DECISION_LAB.{a.run.upper()}.{name}").fetch_pandas_all()
        return None if df is None else df.rename(columns=str.lower)

    rows = []
    for ds, (pattern, emb_name) in SETS.items():
        for m in METHODS:
            df = table(pattern.format(m))
            if df is None:
                continue
            df[["pred", "conf"]] = [parse(r) for r in df.raw]
            rows.append({"dataset": ds, "method": m, **score(df.sort_values("id"), a.target)})
        emb = None if a.no_embeddings else table(emb_name)
        if emb is not None:
            rows.append({"dataset": ds, "method": "EMBED+LOGREG", **score(logreg(emb).sort_values("id"), a.target)})
    out = pd.DataFrame(rows)
    print(out.round(3).to_string(index=False))
    dest = RESULTS / a.run
    dest.mkdir(parents=True, exist_ok=True)
    out.to_csv(dest / "scores.csv", index=False)


if __name__ == "__main__":
    main()

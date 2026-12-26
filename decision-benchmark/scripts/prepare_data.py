"""Downloads the public datasets and prepares deterministic samples for the benchmark.

Output in ../data/ (not part of the repository, see the dataset licences in the README):
  raw/                     raw parquet / CSV files
  b77_test.csv             BANKING77, 32 selected intents, 1,000 rows (stratified)
  b77_train.csv            BANKING77 train for the same intents (supervised baseline)
  b77_labels.csv           32 intents: key, description, order, flags for the 8 / 16 subsets
  csfd_test.csv            CSFD 0-5 stars, 500 rows (balanced)
  csfd_train.csv           CSFD train, 3,000 rows (supervised baseline)
  civil_test.csv           Civil Comments, 1,000 rows (stratified by toxicity)
  civil_train.csv          Civil Comments train, 3,000 rows (supervised baseline)

Run:  python prepare_data.py
"""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import requests

SEED = 20261023
ROOT = Path(__file__).resolve().parent.parent / "data"
RAW = ROOT / "raw"
HF_API = "https://huggingface.co/api/datasets/{id}/parquet/{config}/{split}"


def fetch(url: str, dest: Path) -> Path:
    if dest.exists():
        return dest
    dest.parent.mkdir(parents=True, exist_ok=True)
    r = requests.get(url, timeout=120)
    r.raise_for_status()
    dest.write_bytes(r.content)
    return dest


def hf_parquet(ds_id: str, split: str, config: str = "default", max_files: int = 1) -> pd.DataFrame:
    """Reads the parquet files of the Hugging Face conversion (refs/convert/parquet)."""
    urls = requests.get(HF_API.format(id=ds_id, config=config, split=split), timeout=60).json()
    if isinstance(urls, dict):
        raise RuntimeError(f"{ds_id}/{split}: {urls}")
    frames = []
    for i, url in enumerate(urls[:max_files]):
        p = fetch(url, RAW / ds_id.replace("/", "__") / f"{config}-{split}-{i}.parquet")
        frames.append(pd.read_parquet(p))
    return pd.concat(frames, ignore_index=True)


def stratified(df: pd.DataFrame, col: str, n_per: int, seed: int = SEED) -> pd.DataFrame:
    parts = [g.sample(min(n_per, len(g)), random_state=seed) for _, g in df.groupby(col)]
    return pd.concat(parts).sample(frac=1, random_state=seed).reset_index(drop=True)


# ---------------------------------------------------------------- BANKING77
def banking77():
    base = "https://raw.githubusercontent.com/PolyAI-LDN/task-specific-datasets/master/banking_data/"
    train = pd.read_csv(fetch(base + "train.csv", RAW / "banking77" / "train.csv"))
    test = pd.read_csv(fetch(base + "test.csv", RAW / "banking77" / "test.csv"))
    intents = sorted(test["category"].unique())
    assert len(intents) == 77, len(intents)

    rng = np.random.default_rng(SEED)
    chosen = list(rng.choice(intents, size=32, replace=False))  # order = order of selection
    labels = pd.DataFrame({
        "label_key": chosen,
        # Description = readable intent name. All methods get the same text.
        "description": [c.replace("_", " ").replace("  ", " ") for c in chosen],
        "pick_order": range(1, 33),
    })
    labels["in_8"] = labels["pick_order"] <= 8
    labels["in_16"] = labels["pick_order"] <= 16

    te = test[test["category"].isin(chosen)].rename(columns={"category": "label"})
    tr = train[train["category"].isin(chosen)].rename(columns={"category": "label"})
    # keys only [a-z0-9_] (the original has e.g. "reverted_card_payment?")
    clean = lambda s: s.str.replace(r"[^a-z0-9_]", "", regex=True)
    labels["label_key"] = clean(labels["label_key"])
    labels["description"] = labels["description"].str.rstrip("?")
    te["label"], tr["label"] = clean(te["label"]), clean(tr["label"])
    te = stratified(te, "label", 32)            # 32 x <=40 in test, cut to 1,000 below
    te = te.sample(n=min(1000, len(te)), random_state=SEED).reset_index(drop=True)
    te.insert(0, "id", [f"b77-{i:04d}" for i in range(len(te))])
    tr.insert(0, "id", [f"b77tr-{i:05d}" for i in range(len(tr))])
    return te, tr, labels


# ---------------------------------------------------------------- CSFD
def csfd():
    ds = "fewshot-goes-multilingual/cs_csfd-movie-reviews"
    te = hf_parquet(ds, "test")
    tr = hf_parquet(ds, "train")
    text_col, lab_col = "comment", "rating_int"   # rating_int is 0-5
    te = te.rename(columns={text_col: "text", lab_col: "label"})[["text", "label"]]
    tr = tr.rename(columns={text_col: "text", lab_col: "label"})[["text", "label"]]
    te = stratified(te, "label", 84).head(500)   # 6 levels x ~83
    tr = stratified(tr, "label", 500)            # 3 000
    te.insert(0, "id", [f"csfd-{i:04d}" for i in range(len(te))])
    tr.insert(0, "id", [f"csfdtr-{i:05d}" for i in range(len(tr))])
    return te, tr


# ---------------------------------------------------------------- Civil Comments
def civil():
    ds = "google/civil_comments"
    te = hf_parquet(ds, "test")
    tr = hf_parquet(ds, "train", max_files=1)
    def bucket(t):
        return np.where(t >= 0.5, "toxic", np.where(t > 0, "borderline", "clean"))
    # natural share of the strata in the whole test set (for reweighting calibration)
    full = te[te["text"].str.len().between(20, 2000)]
    natural = pd.Series(bucket(full["toxicity"])).value_counts(normalize=True).to_dict()
    out = []
    for df, n in ((te, 1000), (tr, 3000)):
        df = df[df["text"].str.len().between(20, 2000)].copy()
        df["bucket"] = bucket(df["toxicity"])
        # 40 % toxic, 30 % borderline (0 < t < 0.5), 30 % clean: enough positives for calibration
        parts = [df[df.bucket == "toxic"].sample(int(n * .4), random_state=SEED),
                 df[df.bucket == "borderline"].sample(int(n * .3), random_state=SEED),
                 df[df.bucket == "clean"].sample(n - int(n * .4) - int(n * .3), random_state=SEED)]
        s = pd.concat(parts).sample(frac=1, random_state=SEED).reset_index(drop=True)
        s["label"] = (s["toxicity"] >= 0.5).astype(int)
        out.append(s[["text", "label", "toxicity", "bucket"]].rename(columns={"toxicity": "soft_label"}))
    te, tr = out
    te.insert(0, "id", [f"civ-{i:04d}" for i in range(len(te))])
    tr.insert(0, "id", [f"civtr-{i:05d}" for i in range(len(tr))])
    return te, tr, natural



def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    summary = {}

    te, tr, labels = banking77()
    te.to_csv(ROOT / "b77_test.csv", index=False); tr.to_csv(ROOT / "b77_train.csv", index=False)
    labels.to_csv(ROOT / "b77_labels.csv", index=False)
    summary["b77"] = {"test": len(te), "train": len(tr), "classes": te.label.nunique(),
                      "per_class_min": int(te.label.value_counts().min())}

    te, tr = csfd()
    te.to_csv(ROOT / "csfd_test.csv", index=False); tr.to_csv(ROOT / "csfd_train.csv", index=False)
    summary["csfd"] = {"test": len(te), "train": len(tr), "dist": te.label.value_counts().sort_index().to_dict()}

    te, tr, natural = civil()
    te.to_csv(ROOT / "civil_test.csv", index=False); tr.to_csv(ROOT / "civil_train.csv", index=False)
    summary["civil"] = {"test": len(te), "train": len(tr), "pos_rate": float(te.label.mean()),
                        "natural_bucket_share": {k: round(float(v), 4) for k, v in natural.items()}}

    (ROOT / "SUMMARY.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False, default=str))
    print(json.dumps(summary, indent=2, ensure_ascii=False, default=str))


if __name__ == "__main__":
    sys.exit(main())

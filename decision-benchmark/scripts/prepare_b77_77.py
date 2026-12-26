"""BANKING77 with ALL 77 intents (the public preview allows 2-255 options, the private one 32).

Output in ../data/:
  b77all_test.csv     full official test set, 3,080 rows (77 x 40), shuffled with a seed
  b77all_train.csv    full official train set, 10,003 rows (supervised baseline)
  b77all_labels.csv   77 intents: key, description (readable name, identical for all methods)

Run after prepare_data.py, which downloads the raw CSV files.
"""
from pathlib import Path

import pandas as pd

SEED = 20261023
DATA = Path(__file__).resolve().parent.parent / "data"
RAW = DATA / "raw" / "banking77"


def clean(s: pd.Series) -> pd.Series:
    return s.str.lower().str.replace(r"[^a-z0-9_]", "", regex=True)   # the original has "Refund_not_showing_up"


def main():
    test = pd.read_csv(RAW / "test.csv").rename(columns={"category": "label"})
    train = pd.read_csv(RAW / "train.csv").rename(columns={"category": "label"})
    intents = sorted(test.label.unique())
    assert len(intents) == 77, len(intents)
    labels = pd.DataFrame({"label_key": clean(pd.Series(intents)),
                           "description": [i.lower().replace("_", " ").rstrip("?") for i in intents]})
    assert labels.label_key.is_unique
    test["label"], train["label"] = clean(test.label), clean(train.label)
    te = test.sample(frac=1, random_state=SEED).reset_index(drop=True)
    te.insert(0, "id", [f"b77a-{i:04d}" for i in range(len(te))])
    tr = train.reset_index(drop=True)
    tr.insert(0, "id", [f"b77atr-{i:05d}" for i in range(len(tr))])
    te[["id", "text", "label"]].to_csv(DATA / "b77all_test.csv", index=False)
    tr[["id", "text", "label"]].to_csv(DATA / "b77all_train.csv", index=False)
    labels.to_csv(DATA / "b77all_labels.csv", index=False)
    print(f"test {len(te)}, train {len(tr)}, labels {len(labels)}")


if __name__ == "__main__":
    main()

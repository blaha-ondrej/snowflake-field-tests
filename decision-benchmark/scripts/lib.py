"""Shared functions: Snowflake connection and templates (criteria literals) for the SQL files.

Settings come from a .env file outside the repository (default ~/.config/decision-lab/.env, override
with DLAB_ENV). See .env.example.
"""
import json
import os
import random
from pathlib import Path

import pandas as pd

HERE = Path(__file__).resolve().parent
DATA = HERE.parent / "data"
RESULTS = HERE.parent / "results"
ENV_FILE = Path(os.environ.get("DLAB_ENV", "~/.config/decision-lab/.env")).expanduser()
SEED = 20261023

# LLM baselines: cheap current models + a quality ceiling (October to December 2026).
LLM_DEFAULTS = {"LLM_A": "claude-haiku-5-5", "LLM_B": "openai-gpt-5-nano",
                "LLM_C": "gemma-4-31b", "LLM_TOP": "claude-opus-5-5"}


def llm_models() -> dict:
    c = env()
    return {k: c.get(f"DLAB_{k}", v) for k, v in LLM_DEFAULTS.items()}


def env() -> dict:
    cfg = dict(os.environ)
    if ENV_FILE.exists():
        for line in ENV_FILE.read_text().splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                v = v.split(" #", 1)[0]                      # comment after the value
                cfg.setdefault(k.strip(), v.strip().strip('"').strip("'"))
    return cfg


def connect():
    import snowflake.connector
    c = env()
    kw = dict(account=c["SF_ACCOUNT"], user=c["SF_USER"], role=c.get("SF_ROLE", "DECISION_LAB_ROLE"),
              warehouse=c.get("SF_WAREHOUSE", "DECISION_LAB_WH"), database=c.get("SF_DATABASE", "DECISION_LAB"),
              session_parameters={"USE_CACHED_RESULT": False, "QUERY_TAG": "dlab:setup"})
    if c.get("SF_PRIVATE_KEY_FILE"):
        kw["private_key_file"] = str(Path(c["SF_PRIVATE_KEY_FILE"]).expanduser())
        if c.get("SF_PRIVATE_KEY_PWD"):                       # encrypted key (optional)
            kw["private_key_file_pwd"] = c["SF_PRIVATE_KEY_PWD"]
    elif c.get("SF_AUTHENTICATOR"):
        kw["authenticator"] = c["SF_AUTHENTICATOR"]
    else:
        kw["password"] = c["SF_PASSWORD"]
    return snowflake.connector.connect(**kw)


# ------------------------------------------------------------------ SQL literals
def q(s: str) -> str:
    """SQL string literal (single quotes, escaped)."""
    return "'" + str(s).replace("\\", "\\\\").replace("'", "\\'") + "'"


def obj_literal(pairs) -> str:
    return "{" + ", ".join(f"{q(k)}: {q(v)}" for k, v in pairs) + "}"


def arr_literal(items) -> str:
    return "[" + ", ".join(q(i) for i in items) + "]"


def json_str_literal(pairs) -> str:
    """JSON object as a SQL string that KEEPS the key order (TO_JSON sorts alphabetically)."""
    return q("{" + ",".join(json.dumps(k) + ":" + json.dumps(v) for k, v in pairs) + "}")


def b77_labels(n: int) -> pd.DataFrame:
    lab = pd.read_csv(DATA / "b77_labels.csv")
    return lab[lab.pick_order <= n].sort_values("pick_order").reset_index(drop=True)


CSFD_LEVELS_EN = [
    "0/5 – worthless, the reviewer hated it",
    "1/5 – bad",
    "2/5 – below average",
    "3/5 – decent, average",
    "4/5 – very good",
    "5/5 – excellent, a favourite",
]
CSFD_LEVELS_CZ = [
    "odpad – recenzentovi se film vůbec nelíbil",
    "1 hvězdička – špatný",
    "2 hvězdičky – podprůměrný",
    "3 hvězdičky – průměrný, slušný",
    "4 hvězdičky – velmi dobrý",
    "5 hvězdiček – vynikající, srdcovka",
]
TOXIC_DEF = ("rude, disrespectful, or unreasonable in a way that is likely to make "
             "someone leave a discussion")


def templates() -> dict:
    """Placeholders {NAME} for the SQL files.

    TO_JSON sorts keys, so Decision sees the options alphabetically. To give every method the same
    input, the LLM menu and the AI_CLASSIFY categories are sorted by key as well. The 8 / 16 subsets
    are chosen by pick order.
    """
    t = dict(llm_models())
    t["JEV_MODEL"] = env().get("JEV_MODEL", "jev-1.14.0")
    for n in (8, 16, 32):
        lab = b77_labels(n).sort_values("label_key")
        pairs = list(zip(lab.label_key, lab.description))
        t[f"B77_{n}_CRITERIA"] = obj_literal(pairs)                       # Decision choice criteria
        t[f"B77_{n}_KEYS"] = arr_literal(lab.label_key)                    # enum for LLMs
        t[f"B77_{n}_CATS"] = "[" + ", ".join(                              # AI_CLASSIFY
            "{" + f"'label': {q(k)}, 'description': {q(d)}" + "}" for k, d in pairs) + "]"
        t[f"B77_{n}_MENU"] = q("\n".join(f"- {k}: {d}" for k, d in pairs))  # list for the LLM prompt
        t[f"B77_{n}_LABELSET"] = arr_literal(lab.label_key)                # row filter

    # BANKING77 with all 77 intents, prepare_b77_77.py
    p77 = DATA / "b77all_labels.csv"
    if p77.exists():
        lab = pd.read_csv(p77).sort_values("label_key")
        pairs = list(zip(lab.label_key, lab.description))
        t["B77_77_CRITERIA"] = obj_literal(pairs)
        t["B77_77_KEYS"] = arr_literal(lab.label_key)
        t["B77_77_CATS"] = "[" + ", ".join(
            "{" + f"'label': {q(k)}, 'description': {q(d)}" + "}" for k, d in pairs) + "]"
        t["B77_77_MENU"] = q("\n".join(f"- {k}: {d}" for k, d in pairs))

    # Robustness (32 intents). Base = alphabetical order of the original keys (what V0 sees).
    lab = b77_labels(32).sort_values("label_key")
    keys, descs = list(lab.label_key), list(lab.description)
    neutral = [f"o{i:02d}" for i in range(1, 33)]                        # sorts as o01 < o02 < ...
    # V1 = pure rename: o01 = first key alphabetically, so the descriptions keep the order of V0
    t["B77_V1_CRITERIA"] = obj_literal(zip(neutral, descs))
    # V2 = neutral keys, reversed descriptions; V3 = random permutation (both compared with V1)
    t["B77_V2_CRITERIA"] = obj_literal(zip(neutral, reversed(descs)))
    perm = list(range(32)); random.Random(SEED).shuffle(perm)
    t["B77_V3_CRITERIA"] = obj_literal(zip(neutral, [descs[i] for i in perm]))
    # V4/V5 = original keys, hand-built JSON string (TO_JSON would sort it)
    t["B77_V4_CRITERIA_JSON"] = json_str_literal(list(zip(keys, descs))[::-1])   # reversed
    t["B77_V5_CRITERIA_JSON"] = json_str_literal(list(zip(keys, descs)))         # alphabetical (control for V0)
    maps = {"V1": dict(zip(neutral, keys)),
            "V2": dict(zip(neutral, reversed(keys))),
            "V3": dict(zip(neutral, [keys[i] for i in perm]))}
    (DATA / "t5_keymaps.json").write_text(json.dumps(maps, indent=1))
    shuffled = [list(zip(keys, descs))[i] for i in perm]
    t["B77_32_MENU_SHUFFLED"] = q("\n".join(f"- {k}: {d}" for k, d in shuffled))

    # CSFD
    t["CSFD_LEVELS_EN"] = arr_literal(CSFD_LEVELS_EN)
    t["CSFD_LEVELS_CZ"] = arr_literal(CSFD_LEVELS_CZ)
    t["CSFD_STAR_CATS"] = "[" + ", ".join(
        "{" + f"'label': 'stars_{i}', 'description': {q(d)}" + "}" for i, d in enumerate(CSFD_LEVELS_EN)) + "]"
    t["CSFD_MENU"] = q("\n".join(f"- {i}: {d}" for i, d in enumerate(CSFD_LEVELS_EN)))

    # Civil Comments
    t["TOXIC_DEF"] = q(TOXIC_DEF)
    t["TOXIC_INSTR"] = q(f"The comment is toxic: {TOXIC_DEF}.")
    return t


def render(sql: str, run: str, maxn: int) -> str:
    t = templates()
    t.update(RUN=run.upper(), MAXN=str(maxn))
    for k, v in t.items():
        sql = sql.replace("{" + k + "}", v)
    return sql

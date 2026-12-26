# Snowflake Decision benchmark

Snowflake Decision against Jev, `AI_CLASSIFY`, four LLMs and a supervised baseline on public text classification data. Article: [I tested Snowflake Decision](https://medium.com/snowflake/i-tested-snowflake-decision-opus-level-accuracy-at-under-1-of-the-cost-a9931c36da4d).

## Results: BANKING77, all 77 intents

| Method | Rows | Accuracy | Coverage at 95 % target | Accuracy when automated |
|---|---|---|---|---|
| Embeddings + logistic regression (trained on 10,003 labelled rows) | 3,080 | 92.5 % | 97 % | |
| **Snowflake Decision** | 3,080 | **89.7 %** | **91 %** | 93.5 % |
| Claude Opus 5.5 | 500 | 88.8 % | 68 % | 96.6 % |
| Claude Haiku 5.5 | 3,080 | 80.1 % | 35 % | 95.2 % |
| Jev (called from a UDF) | 3,080 | 80.1 % | 60 % | 94.2 % |
| Gemma 4 31B | 3,080 | 79.1 % | 0 % | |
| `AI_CLASSIFY` | 1,000 | 75.8 % | no probability | |
| GPT-5 nano | 1,000 | 68.0 % | 5 % | 84.2 % |

*Coverage* is the share of rows the method can handle alone. The threshold is picked on 30 % of the rows so that the automated answers are 95 % right, and then measured on the other 70 %. With small coverage the achieved accuracy is noisy.

![How many of 100 messages can skip a person](results/automation.png)

## Run it

1. `sql/00_account_setup.sql` as ACCOUNTADMIN, after filling in the placeholders. For Jev also `sql/02_jev_external_access.sql` (after step 3).
2. Copy `.env.example` to `~/.config/decision-lab/.env` and fill it in.
3. Install, prepare the data and create the schemas:

```bash
cd scripts
pip install -r requirements.txt
python prepare_data.py
python prepare_b77_77.py
python run_sql.py ../sql/01_setup.sql --run setup
python load_data.py
```

4. Start with the pilot (100 rows per dataset), check the credits, then switch to `--run main`:

```bash
python run_sql.py ../sql/17_choice_b77_77.sql --run pilot --dry   # print the SQL only
python run_sql.py ../sql/17_choice_b77_77.sql --run pilot
python score.py --run pilot
```

| SQL file | Test |
|---|---|
| `10_choice_b77` | choice between 32, 16 and 8 intents |
| `11_score_csfd` | 0 to 5 star score of Czech film reviews |
| `12_noul_civil` | yes/no toxicity |
| `13_robustness_b77` | repeated runs, renamed keys, changed option order |
| `15_jev_udf` | Jev through External Access and a Python UDF |
| `16_throughput` | rows per second, full and fast model |
| `17_choice_b77_77` | all 77 intents, the table above |

`score.py` covers the BANKING77 files (10, 15 and 17). The other tests leave their raw answers in the `MAIN` schema.

## Data

The datasets are downloaded by the scripts and are not part of this repository.

| Dataset | Licence |
|---|---|
| BANKING77 | CC BY 4.0 |
| Civil Comments | CC0 |
| ČSFD film reviews | CC BY-SA 4.0 |

The model names in the SQL are the ones available in my region. Decision-fast was in the private preview and may no longer be callable, so its blocks can fail.

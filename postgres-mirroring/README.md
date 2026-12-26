# Snowflake Postgres mirroring benchmark

Two days of measurements on `STANDARD_M` (1 vCPU, 4 GB), the smallest instance that supports mirroring, in AWS eu-central-1. Article: [I benchmarked Snowflake Postgres mirroring for two days](https://medium.com/snowflake/i-benchmarked-snowflake-postgres-mirroring-for-two-days-here-are-the-numbers-b50eba22b8de).

## Results

**Latency from commit** (`t1_latency.py`). `$live` does not depend on the refresh interval, the table does.

| Refresh interval | N | `$live` p50 / p90 | Table p50 / p90 | Table max |
|---|---|---|---|---|
| 30 seconds | 40 | 21 / 36 s | 29 / 41 s | 52 s |
| 2 minutes | 40 | 26 / 37 s | 77 / 122 s | 133 s |
| 10 minutes | 49 | 26 / 37 s | 330 / 559 s | 602 s |

![Latency by refresh interval](latency.png)

**Apply cost** (`t2_cost_windows.py`), credits per hour:

| Refresh interval | Idle | Under load |
|---|---|---|
| 30 seconds | 0.063 | 0.250 |
| 2 minutes | 0.019 | 0.067 |
| 10 minutes | 0.018 | 0.029 |

**Impact on the source** (`t3_source_impact.py`), transactions per second:

| Transaction | No mirror | Mirror, other table | Mirrored table |
|---|---|---|---|
| 1-row INSERT | 989 | 911 (−8 %) | 889 (−10 %) |
| 1-row INSERT, 4 clients | 2,332 | 2,176 (−7 %) | 2,115 (−9 %) |
| 100-row INSERT | 522 | 461 (−12 %) | 367 (−30 %) |
| 1-row UPDATE | 540 | 446 (−17 %) | 450 (−17 %) |
| 1-row UPDATE, 4 clients | 1,513 | 1,251 (−17 %) | 1,259 (−17 %) |
| 10,000-row INSERT | 8.2 | 7.7 (−7 %) | 5.5 (−33 %) |

**Bulk changes** (`t4_bulk.py`), latency measured from the (last) commit:

| Step | Write | `$live` | Table | Peak slot lag |
|---|---|---|---|---|
| INSERT 1M, one transaction | 8.5 s | 42 s | 44 s | 175 MB |
| INSERT 5M, one transaction | 53 s | 54 s | 58 s | 330 MB |
| INSERT 5M, 50 × 100k | 74 s | 28 s | 30 s | 403 MB |
| UPDATE 10 % (1.1M rows) | 18 s | 35 s | 58 s | 1 GB |
| DELETE 2M | 31 s | 11 s | 23 s | 435 MB |

## Run it

1. Steps 1 to 4 of `sql/00_snowflake_setup.sql`. Replace the role and the sample IP addresses.
2. `sql/01_postgres_setup.sql` in Postgres.
3. Copy `.env.example` to `~/.config/pg-mirror-bench/.env`, fill it in and run `pip install -r requirements.txt`.
4. The baseline has to run **before** the mirror exists: `python t3_source_impact.py --no-mirror --reps 2`.
5. Step 6 of `sql/00_snowflake_setup.sql` creates the mirror.
6. Run the tests and check consistency after each one:

```bash
python mirror_ctl.py interval '2 minutes'
python t1_latency.py --label 2min
python t3_source_impact.py
python t4_bulk.py
python t2_cost_windows.py       # 12 hours, run it overnight
python verify.py --wait 600
```

7. The next day evaluate the credits with `sql/90_costs.sql`, then run `sql/99_cleanup.sql`.

Every script writes JSON lines to `results/`. The refresh interval can be 30 seconds or longer.

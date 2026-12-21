# astrafy-bch-dbt

dbt-core project for the Astrafy take-home (Part 2). It models the public
Bitcoin Cash dataset (`bigquery-public-data.crypto_bitcoin_cash`) into:

1. **`bch_staging.stg_bch__transactions`**: transactions from the last 3 months
2. **`bch_marts.mart_bch__address_balances`**: balance per address, excluding
   every address that took part in a coinbase transaction

A GitHub Actions workflow runs dbt on every pull request.

Infrastructure (project, datasets, service account, keyless auth) is in
[`astrafy-bch-terraform`](https://github.com/faridamajidli/astrafy-bch-terraform).

## Lineage

```mermaid
flowchart LR
  SRC[(crypto_bitcoin_cash<br/>.transactions)] --> STG[stg_bch__transactions<br/>table, partitioned by month]
  STG --> INT[int_bch__address_flows<br/>ephemeral]
  INT --> MART[mart_bch__address_balances<br/>table]
```

| Model | Materialization | Dataset | What it does |
|---|---|---|---|
| `stg_bch__transactions` | table, partitioned by `block_timestamp_month` | `bch_staging` | Last 3 months of transactions. Renames `hash` → `transaction_hash`. |
| `int_bch__address_flows` | ephemeral (CTE) | none | Unnests inputs and outputs into one row per (tx, address, direction). Outputs count `+value`, inputs count `-value`. |
| `mart_bch__address_balances` | table | `bch_marts` | Sums the flows per address and drops coinbase addresses |

## Assumptions (please read)

1. **"Transaction on Coinbase" = coinbase transaction**, i.e. `is_coinbase = true`.
   That's the first transaction of every block, which mints the block reward. It
   has no real input, so the addresses involved are the ones receiving
   the reward (miners and pools). I read it this way rather than as the
   Coinbase exchange, because the dataset has no exchange labels and
   `is_coinbase` is a first-class column.
2. **Balance = received − sent** (UTXO model): outputs paying an address add
   value, and inputs spending from it subtract value.
3. **"Current balance" is computed over the staging window.** The brief asks
   for staging to hold only 3 months, and the mart builds on staging. So the
   balance is the *net flow over the last 3 months*, not a lifetime balance.
   Coins received before the window and spent inside it make some balances
   **negative**. A true lifetime balance would need the full history, which
   scans the whole table and leaves the free tier.
4. **Multisig.** When an output lists several addresses, the full value is
   given to each of them. This follows the blockchain-etl example queries.
   Outputs with no decodable address (e.g. `OP_RETURN`) are ignored.
5. **Values** are kept in satoshis (`*_sat`), and `balance_bch = balance_sat / 1e8`.
6. **Window = the last 3 months *of available data*.** The public BCH
   dataset stopped being updated in **May 2024** (its newest partition is
   2024-05, last modified 2024-05-14, as shown by
   `INFORMATION_SCHEMA.PARTITIONS`). A window ending today would be empty, so
   the window is `[as_of_date − 3 months, as_of_date]`, where `as_of_date`
   defaults to `latest`: the day of the newest block in the source. The
   `as_of_date()` macro finds it at run time with two cheap queries (partition
   metadata, then one partition's timestamps) and injects it as a constant,
   so partition pruning still works. If Google resumes updates, the window
   moves forward on its own. Overrides:
   `dbt run --vars '{as_of_date: "2024-03-31"}'`, `{as_of_date: today}`,
   `{lookback_months: 6}`.

## Cost controls

- **Partition pruning.** The source is partitioned by `block_timestamp_month`.
  Staging filters on that column with constant expressions, so BigQuery
  scans only ~4 monthly partitions. A second filter on `block_timestamp`
  trims the window to the exact day.
- **`maximum_bytes_billed`** (50 GB) in `profiles.yml`. A query that would scan
  more fails instead of billing.
- **Ephemeral intermediate model.** It stores nothing extra, and the mart reads
  only the staging table, never the raw source.

## Data quality

- Generic tests: `not_null` / `unique` on `transaction_hash` and `address`.
- `tests/assert_no_coinbase_address_in_mart.sql`: no coinbase address in the mart.
- `tests/assert_balance_equals_received_minus_sent.sql`: the balance matches its parts.
- `dbt source freshness`: reports how stale the public dataset is. It currently
  **errors on purpose**, because the source has not been updated since May
  2024. That's why the window is anchored to the latest data (assumption 6).

## Run locally

```bash
python3.12 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

gcloud auth application-default login
export GCP_PROJECT_ID=<terraform output project_id>

dbt debug            # checks the connection
dbt source freshness # is the public data recent?
dbt run
dbt test
```

`profiles.yml` lives in the repo and holds no secrets. Auth comes from
Application Default Credentials, which are your `gcloud` login locally and
Workload Identity Federation in CI.

## CI: `.github/workflows/dbt-ci.yml`

Triggers on `pull_request` (`opened`, `synchronize` = new commit pushed,
`reopened`), plus a manual `workflow_dispatch`.

1. Check out the code.
2. **Authenticate to Google Cloud** with `google-github-actions/auth`.
   The run swaps its GitHub OIDC token for short-lived credentials of the
   `dbt-runner` service account created by Terraform. No JSON key is involved.
3. Install Python 3.12, dbt-core and dbt-bigquery (`requirements.txt`).
4. `dbt debug`, then **`dbt run`**, then `dbt test`.

Repository variables to set (values from `terraform output`):
`GCP_PROJECT_ID`, `GCP_SERVICE_ACCOUNT`, `GCP_WORKLOAD_IDENTITY_PROVIDER`.

### Possible improvements

- Build each PR into its own dataset (e.g. `bch_pr_<number>`) and drop it on
  merge, so PRs never overwrite the shared tables. This would need dataset
  create rights for the SA, which the brief's least-privilege setup avoids.
- `dbt build --select state:modified+` with a production manifest (slim CI).
- SQLFluff linting, and `dbt docs` published to GitHub Pages.
- Make the staging model incremental (`insert_overwrite` on the month partition).

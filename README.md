# Trading data pipeline

Daily end-of-day prices for a watchlist of US-listed stocks and ETFs, fetched from the
[Tiingo API](https://www.tiingo.com/documentation/end-of-day) and processed on Databricks Free Edition
through bronze, silver and gold layers into a dashboard.

## Layout

```text
trading-data-pipeline/
├── .github/workflows/
│   └── store_tiingo_secret.yml   # one-off: puts the Tiingo token into a Databricks secret scope
├── notebooks/
│   ├── 00_setup.py               # catalog, schema, landing volume, watchlist, holdings
│   └── 01_fetch_prices.py        # calls Tiingo, writes JSON files to the landing volume
└── src/
    └── tiingo_client.py          # API calls and JSON formatting (no Spark, so it can be unit tested)
```

## Phase 1: get data landing

1. **Push these files** to the GitHub repo and pull the Git folder in Databricks.
2. **Store the token in Databricks:** GitHub → Actions → *Store Tiingo token in Databricks* → Run workflow.
   It uses the `TIINGO_TOKEN`, `DATABRICKS_HOST` and `DATABRICKS_TOKEN` repository secrets.
3. **Run `notebooks/00_setup`** in Databricks. It creates `trading_dev.markets`, the `landing` volume,
   and seeds `watchlist` (10 example tickers) and `holdings` (3 made-up positions).
4. **Backfill:** open `notebooks/01_fetch_prices`, set the `mode` widget to `backfill`, and run all.
   One call per ticker fetches about 2 years of history.
5. **Check the files:** Catalog → `trading_dev` → `markets` → `landing` → `prices/`.

After the backfill, leave `mode` on `incremental`: each run fetches the last 7 days. The overlap is
intentional and is resolved in silver (Phase 2).

## Free-plan limits

Tiingo's free plan allows 50 requests per hour and 1,000 per day. This project makes one request per
ticker per run, so a watchlist of up to about 40 tickers is safe.

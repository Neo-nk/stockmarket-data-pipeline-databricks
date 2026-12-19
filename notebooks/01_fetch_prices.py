# Databricks notebook source
# /// script
# [tool.databricks.environment]
# environment_version = "6"
# ///
# MAGIC %md
# MAGIC # 01 · Fetch prices from Tiingo
# MAGIC
# MAGIC One API call per active ticker in `watchlist`. Each ticker's rows are written as one newline-delimited
# MAGIC JSON file to the landing volume:
# MAGIC
# MAGIC `/Volumes/<catalog>/markets/landing/prices/fetch_date=YYYY-MM-DD/<TICKER>.json`
# MAGIC
# MAGIC | Parameter | Default | Meaning |
# MAGIC | --- | --- | --- |
# MAGIC | `catalog` | `trading_dev` | Same value as in `00_setup` |
# MAGIC | `mode` | `incremental` | `incremental` fetches the last `lookback_days`; `backfill` fetches from `backfill_start` |
# MAGIC | `lookback_days` | `7` | Covers weekends, holidays and late corrections. Overlapping days are fine: silver keeps one row per ticker and day |
# MAGIC | `backfill_start` | 2 years ago | First date for a backfill |
# MAGIC
# MAGIC The Tiingo token is read from the Databricks secret scope `trading`, key `tiingo_token`.

# COMMAND ----------

import os
import sys
import time
from datetime import date, datetime, timedelta, timezone

# Make ../src importable (works in a Git folder; the notebook's folder is the working directory)
sys.path.insert(0, os.path.abspath(os.path.join(os.getcwd(), "..", "src")))
from tiingo_client import fetch_daily_prices, to_json_lines

# COMMAND ----------

dbutils.widgets.text("catalog", "trading_dev")
dbutils.widgets.dropdown("mode", "incremental", ["incremental", "backfill"])
dbutils.widgets.text("lookback_days", "7")
dbutils.widgets.text("backfill_start", (date.today() - timedelta(days=730)).isoformat())

catalog = dbutils.widgets.get("catalog")
mode = dbutils.widgets.get("mode")
lookback_days = int(dbutils.widgets.get("lookback_days"))
backfill_start = date.fromisoformat(dbutils.widgets.get("backfill_start"))

token = dbutils.secrets.get(scope="trading", key="tiingo_token")

end_date = date.today()
start_date = backfill_start if mode == "backfill" else end_date - timedelta(days=lookback_days)
fetched_at = datetime.now(timezone.utc)
out_dir = f"/Volumes/{catalog}/markets/landing/prices/fetch_date={end_date.isoformat()}"
os.makedirs(out_dir, exist_ok=True)

print(f"Mode: {mode} | {start_date} to {end_date} | writing to {out_dir}")

# COMMAND ----------

mode = "backfill"

# COMMAND ----------

tickers = [r.ticker for r in spark.table(f"{catalog}.markets.watchlist").filter("active").select("ticker").collect()]
print(f"{len(tickers)} tickers: {', '.join(tickers)}")

written, failed = {}, {}
for ticker in tickers:
    try:
        rows = fetch_daily_prices(ticker, start_date, end_date, token)
        # A timestamp in the name keeps a second run on the same day from overwriting the first
        path = f"{out_dir}/{ticker.upper()}_{fetched_at.strftime('%H%M%S')}.json"
        with open(path, "w") as f:
            f.write(to_json_lines(ticker, rows, fetched_at))
        written[ticker] = len(rows)
        print(f"  {ticker}: {len(rows)} rows")
    except Exception as e:
        failed[ticker] = str(e)
        print(f"  {ticker}: FAILED - {e}")
    time.sleep(1)  # be gentle with the free plan (50 requests per hour)

# COMMAND ----------

# Hand results to later tasks in the job, e.g. {{tasks.fetch_prices.values.rows_written}}
dbutils.jobs.taskValues.set(key="rows_written", value=sum(written.values()))
dbutils.jobs.taskValues.set(key="failed_tickers", value=list(failed))

print(f"Done: {sum(written.values())} rows from {len(written)} tickers; {len(failed)} failed")

# Fail the task (and the job) only if every ticker failed; partial failures are reported above
if tickers and not written:
    raise RuntimeError(f"Every ticker failed: {failed}")

# COMMAND ----------

# MAGIC %sql
# MAGIC SELECT ticker,
# MAGIC        count(*)  AS trading_days,
# MAGIC        min(date) AS first_day,
# MAGIC        max(date) AS last_day
# MAGIC FROM read_files('/Volumes/trading_dev/markets/landing/prices/', format => 'json')
# MAGIC GROUP BY ticker
# MAGIC ORDER BY ticker;

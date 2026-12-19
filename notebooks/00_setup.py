# Databricks notebook source
# /// script
# [tool.databricks.environment]
# environment_version = "6"
# ///
# MAGIC %md
# MAGIC # 00 · Setup
# MAGIC
# MAGIC Run once by hand. Safe to re-run: nothing is overwritten.
# MAGIC
# MAGIC | Creates | Holds |
# MAGIC | --- | --- |
# MAGIC | Catalog `trading_dev`, schema `markets` | Every table in the project |
# MAGIC | Volume `markets.landing` | Raw JSON files from Tiingo, under `prices/` |
# MAGIC | Table `markets.watchlist` | The tickers to fetch (edit freely) |
# MAGIC | Table `markets.holdings` | Your portfolio for the tracker (edit freely) |
# MAGIC
# MAGIC **If `CREATE CATALOG` fails**, set the `catalog` widget to `workspace` and re-run; the schema then goes in the
# MAGIC built-in `workspace` catalog. Use the same value in the fetch notebook.

# COMMAND ----------

dbutils.widgets.text("catalog", "trading_dev")
catalog = dbutils.widgets.get("catalog")
schema = f"{catalog}.markets"

spark.sql(f"CREATE CATALOG IF NOT EXISTS {catalog}")
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {schema}")
spark.sql(f"CREATE VOLUME IF NOT EXISTS {schema}.landing")
dbutils.fs.mkdirs(f"/Volumes/{catalog}/markets/landing/prices")
print(f"Ready: {schema} and /Volumes/{catalog}/markets/landing/prices")

# COMMAND ----------

# MAGIC %md
# MAGIC ## Watchlist
# MAGIC A starting list of well-known US-listed stocks and ETFs, plus `EZA` (iShares MSCI South Africa ETF).
# MAGIC These are examples to get data flowing, not recommendations: change them with normal SQL,
# MAGIC e.g. `INSERT INTO trading_dev.markets.watchlist VALUES ('KO', 'Coca-Cola', 'stock', true)`.
# MAGIC Set `active = false` to stop fetching a ticker without deleting it.

# COMMAND ----------

spark.sql(f"""
    CREATE TABLE IF NOT EXISTS {schema}.watchlist (
        ticker STRING NOT NULL,
        name STRING,
        asset_type STRING,   -- 'stock' or 'etf'
        active BOOLEAN
    )
""")

if spark.table(f"{schema}.watchlist").count() == 0:
    spark.sql(f"""
        INSERT INTO {schema}.watchlist VALUES
          ('SPY',   'SPDR S&P 500 ETF',              'etf',   true),
          ('QQQ',   'Invesco QQQ (Nasdaq-100)',      'etf',   true),
          ('VTI',   'Vanguard Total Stock Market',   'etf',   true),
          ('EZA',   'iShares MSCI South Africa ETF', 'etf',   true),
          ('AAPL',  'Apple',                         'stock', true),
          ('MSFT',  'Microsoft',                     'stock', true),
          ('NVDA',  'NVIDIA',                        'stock', true),
          ('AMZN',  'Amazon',                        'stock', true),
          ('GOOGL', 'Alphabet',                      'stock', true),
          ('JPM',   'JPMorgan Chase',                'stock', true)
    """)
    print("Seeded the watchlist with 10 tickers")

display(spark.table(f"{schema}.watchlist"))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Holdings
# MAGIC Made-up sample positions so the portfolio tracker has something to show. Replace them with your own
# MAGIC (real or pretend): `DELETE FROM trading_dev.markets.holdings`, then insert yours.

# COMMAND ----------

spark.sql(f"""
    CREATE TABLE IF NOT EXISTS {schema}.holdings (
        ticker STRING NOT NULL,
        quantity DOUBLE,
        buy_date DATE,
        buy_price DOUBLE
    )
""")

if spark.table(f"{schema}.holdings").count() == 0:
    spark.sql(f"""
        INSERT INTO {schema}.holdings VALUES
          ('SPY',  5,  DATE'2025-01-02', 585.00),
          ('EZA',  20, DATE'2025-03-03', 45.00),
          ('MSFT', 3,  DATE'2025-06-02', 460.00)
    """)
    print("Seeded holdings with 3 sample positions")

display(spark.table(f"{schema}.holdings"))

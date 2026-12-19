-- Silver, step 1: typed, renamed columns with data-quality expectations.
-- A temporary view: it isn't stored, it only feeds the AUTO CDC flow below.
-- Rows that break a DROP rule are dropped and counted in the event log;
-- a FAIL rule stops the update so bad data never reaches silver.

CREATE TEMPORARY VIEW prices_clean (
  CONSTRAINT ticker_present  EXPECT (ticker IS NOT NULL)            ON VIOLATION DROP ROW,
  CONSTRAINT price_positive  EXPECT (adj_close > 0)                 ON VIOLATION DROP ROW,
  CONSTRAINT volume_not_neg  EXPECT (volume >= 0),
  CONSTRAINT not_in_future   EXPECT (trade_date <= current_date())  ON VIOLATION FAIL UPDATE
)
AS
SELECT
  upper(ticker)                                   AS ticker,
  to_date(left(CAST(date AS STRING), 10))         AS trade_date,
  CAST(open        AS DOUBLE)                     AS open,
  CAST(high        AS DOUBLE)                     AS high,
  CAST(low         AS DOUBLE)                     AS low,
  CAST(close       AS DOUBLE)                     AS close,
  CAST(volume      AS BIGINT)                     AS volume,
  CAST(adjOpen     AS DOUBLE)                     AS adj_open,
  CAST(adjHigh     AS DOUBLE)                     AS adj_high,
  CAST(adjLow      AS DOUBLE)                     AS adj_low,
  CAST(adjClose    AS DOUBLE)                     AS adj_close,
  CAST(adjVolume   AS BIGINT)                     AS adj_volume,
  CAST(divCash     AS DOUBLE)                     AS div_cash,
  CAST(splitFactor AS DOUBLE)                     AS split_factor,
  CAST(fetched_at  AS TIMESTAMP)                  AS fetched_at,
  ingested_at,
  source_file
FROM STREAM(prices_bronze);


-- Silver, step 2: one row per ticker per trading day.
-- AUTO CDC upserts on (ticker, trade_date). When the 7-day lookback brings a
-- day in again, the row with the later fetched_at wins, so Tiingo's
-- corrections replace the old values and duplicates never pile up.
-- SCD Type 1 = keep only the latest version, no history.

CREATE OR REFRESH STREAMING TABLE prices_silver
COMMENT 'Clean daily prices: one row per ticker per trading day, latest fetch wins';

CREATE FLOW prices_silver_cdc
AS AUTO CDC INTO prices_silver
FROM STREAM(prices_clean)
KEYS (ticker, trade_date)
SEQUENCE BY fetched_at
COLUMNS * EXCEPT (source_file)
STORED AS SCD TYPE 1;

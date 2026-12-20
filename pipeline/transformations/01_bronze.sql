-- Bronze: every JSON row from the landing volume, as it arrived.
-- Auto Loader (STREAM read_files) only picks up files it hasn't seen before,
-- so each pipeline update processes just the newest fetch.
-- The overlap between fetches (the 7-day lookback) is kept here on purpose;
-- silver collapses it.
--
-- :landing_path comes from the pipeline's Configuration settings in databricks,
-- e.g. /Volumes/trading_dev/markets/landing/prices/

CREATE OR REFRESH STREAMING TABLE prices_bronze
COMMENT 'Raw Tiingo end-of-day prices: one row per ticker, per day, per fetch'
AS
SELECT
  *,
  _metadata.file_path AS source_file,
  current_timestamp() AS ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'json'
);

-- Checks to run in the SQL editor after the first pipeline update.

-- 1. Silver has exactly one row per ticker per day (expect ~511 each, no duplicates).
SELECT ticker, count(*) AS rows, count(DISTINCT trade_date) AS days,
       min(trade_date) AS first_day, max(trade_date) AS last_day
FROM trading_dev.markets.prices_silver
GROUP BY ticker
ORDER BY ticker;

-- 2. Bronze keeps the overlap, silver collapses it.
SELECT
  (SELECT count(*) FROM trading_dev.markets.prices_bronze) AS bronze_rows,
  (SELECT count(*) FROM trading_dev.markets.prices_silver) AS silver_rows;

-- 3. Latest indicators per ticker.
SELECT *
FROM trading_dev.markets.indicators
QUALIFY row_number() OVER (PARTITION BY ticker ORDER BY trade_date DESC) = 1
ORDER BY ticker;

-- 4. Portfolio on the latest day.
SELECT ticker, quantity, buy_price, close,
       round(market_value, 2) AS market_value,
       round(unrealised_gain, 2) AS gain,
       round(unrealised_return * 100, 1) AS return_pct
FROM trading_dev.markets.portfolio_value
WHERE trade_date = (SELECT max(trade_date) FROM trading_dev.markets.portfolio_value)
ORDER BY ticker;

-- 5. Alerts in the last 30 days.
SELECT *
FROM trading_dev.markets.alerts
WHERE trade_date >= date_sub(current_date(), 30)
ORDER BY trade_date DESC, ticker;

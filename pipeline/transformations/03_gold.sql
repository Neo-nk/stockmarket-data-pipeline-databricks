-- Gold: materialized views for the dashboard and alerts.
-- Each one is recomputed from prices_silver on every pipeline update
-- (incrementally where the engine can), so they're always in step with silver.


-- Daily and cumulative returns, from adjusted close (includes dividends and splits),
-- plus 20-day volatility: the standard deviation of the last 20 daily returns,
-- annualised by multiplying by the square root of 252 trading days.
CREATE OR REFRESH MATERIALIZED VIEW daily_returns
COMMENT 'Daily and cumulative returns and 20-day volatility per ticker, from adjusted close'
AS
WITH r AS (
  SELECT
    ticker,
    trade_date,
    close,
    adj_close,
    volume,
    adj_close / lag(adj_close) OVER w - 1                    AS daily_return,
    adj_close / first_value(adj_close) OVER w_all - 1        AS cumulative_return
  FROM prices_silver
  WINDOW
    w     AS (PARTITION BY ticker ORDER BY trade_date),
    w_all AS (PARTITION BY ticker ORDER BY trade_date
              ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
)
SELECT
  *,
  CASE WHEN count(daily_return) OVER w20 = 20
       THEN stddev_samp(daily_return) OVER w20 * sqrt(252)
  END AS volatility_20d
FROM r
WINDOW w20 AS (PARTITION BY ticker ORDER BY trade_date
               ROWS BETWEEN 19 PRECEDING AND CURRENT ROW);


-- Technical indicators: 20- and 50-day simple moving averages, 14-day RSI.
-- Each is NULL until there are enough days to compute it.
-- RSI here uses simple 14-day averages of gains and losses (Cutler's RSI);
-- charting sites often use Wilder's smoothing, so values can differ by a few points.
CREATE OR REFRESH MATERIALIZED VIEW indicators
COMMENT 'SMA 20/50 and RSI 14 per ticker per day'
AS
WITH changes AS (
  SELECT
    ticker,
    trade_date,
    adj_close,
    adj_close - lag(adj_close) OVER (PARTITION BY ticker ORDER BY trade_date) AS change
  FROM prices_silver
),
rolling AS (
  SELECT
    *,
    avg(adj_close)  OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 19 PRECEDING AND CURRENT ROW) AS avg_20,
    count(*)        OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 19 PRECEDING AND CURRENT ROW) AS n_20,
    avg(adj_close)  OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 49 PRECEDING AND CURRENT ROW) AS avg_50,
    count(*)        OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 49 PRECEDING AND CURRENT ROW) AS n_50,
    avg(CASE WHEN change > 0 THEN change ELSE 0 END)
                    OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 13 PRECEDING AND CURRENT ROW) AS avg_gain,
    avg(CASE WHEN change < 0 THEN -change ELSE 0 END)
                    OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 13 PRECEDING AND CURRENT ROW) AS avg_loss,
    count(change)   OVER (PARTITION BY ticker ORDER BY trade_date ROWS BETWEEN 13 PRECEDING AND CURRENT ROW) AS n_changes
  FROM changes
)
SELECT
  ticker,
  trade_date,
  adj_close,
  CASE WHEN n_20 = 20 THEN avg_20 END AS sma_20,
  CASE WHEN n_50 = 50 THEN avg_50 END AS sma_50,
  CASE
    WHEN n_changes < 14 THEN NULL
    WHEN avg_loss = 0   THEN 100.0
    ELSE 100 - 100 / (1 + avg_gain / avg_loss)
  END AS rsi_14
FROM rolling;


-- Portfolio: value of each holding on every trading day since it was bought.
-- Uses the actual close (not adjusted), so it matches your broker's price.
-- Not handled yet: stock splits after the buy date, and dividends received.
CREATE OR REFRESH MATERIALIZED VIEW portfolio_value
COMMENT 'Daily market value and unrealised gain per holding'
AS
SELECT
  p.trade_date,
  h.ticker,
  h.quantity,
  h.buy_date,
  h.buy_price,
  p.close                                   AS close,
  h.quantity * p.close                      AS market_value,
  h.quantity * h.buy_price                  AS cost_basis,
  h.quantity * (p.close - h.buy_price)      AS unrealised_gain,
  p.close / h.buy_price - 1                 AS unrealised_return
FROM holdings AS h
JOIN prices_silver AS p
  ON  p.ticker = h.ticker
  AND p.trade_date >= h.buy_date;


-- Alerts: one row each time a condition is crossed.
--   golden_cross / death_cross : SMA 20 crosses above / below SMA 50
--   rsi_overbought / oversold  : RSI 14 crosses above 70 / below 30
--   big_move                   : daily return of 5% or more either way
-- Crossings only (not every day a condition holds), so each event alerts once.
CREATE OR REFRESH MATERIALIZED VIEW alerts
COMMENT 'Trading signals per ticker per day, for the dashboard and SQL alerts'
AS
WITH signals AS (
  SELECT
    i.ticker,
    i.trade_date,
    i.adj_close,
    i.sma_20,
    i.sma_50,
    i.rsi_14,
    lag(i.sma_20) OVER w AS prev_sma_20,
    lag(i.sma_50) OVER w AS prev_sma_50,
    lag(i.rsi_14) OVER w AS prev_rsi_14,
    r.daily_return
  FROM indicators AS i
  JOIN daily_returns AS r
    ON r.ticker = i.ticker AND r.trade_date = i.trade_date
  WINDOW w AS (PARTITION BY i.ticker ORDER BY i.trade_date)
)
SELECT ticker, trade_date, 'golden_cross' AS alert_type, adj_close AS price,
       sma_20 AS value, 'SMA 20 crossed above SMA 50' AS detail
FROM signals
WHERE prev_sma_20 <= prev_sma_50 AND sma_20 > sma_50

UNION ALL
SELECT ticker, trade_date, 'death_cross', adj_close,
       sma_20, 'SMA 20 crossed below SMA 50'
FROM signals
WHERE prev_sma_20 >= prev_sma_50 AND sma_20 < sma_50

UNION ALL
SELECT ticker, trade_date, 'rsi_overbought', adj_close,
       rsi_14, 'RSI 14 rose above 70'
FROM signals
WHERE prev_rsi_14 <= 70 AND rsi_14 > 70

UNION ALL
SELECT ticker, trade_date, 'rsi_oversold', adj_close,
       rsi_14, 'RSI 14 fell below 30'
FROM signals
WHERE prev_rsi_14 >= 30 AND rsi_14 < 30

UNION ALL
SELECT ticker, trade_date, 'big_move', adj_close,
       daily_return,
       CASE WHEN daily_return > 0 THEN 'Up 5% or more in a day' ELSE 'Down 5% or more in a day' END
FROM signals
WHERE abs(daily_return) >= 0.05;

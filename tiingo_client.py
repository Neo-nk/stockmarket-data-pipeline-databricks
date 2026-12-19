"""Small Tiingo end-of-day client.

Kept free of Spark and dbutils so the logic can be unit tested with pytest (Phase 5).
Docs: https://www.tiingo.com/documentation/end-of-day
"""

import json
import time
from datetime import date, datetime, timezone

import requests

BASE_URL = "https://api.tiingo.com/tiingo/daily/{ticker}/prices"


def build_params(start_date: date, end_date: date) -> dict:
    """Query parameters for one daily-prices request."""
    return {
        "startDate": start_date.isoformat(),
        "endDate": end_date.isoformat(),
        "format": "json",
        "resampleFreq": "daily",
    }


def fetch_daily_prices(ticker: str, start_date: date, end_date: date, token: str,
                       session=None, max_retries: int = 3, backoff_seconds: int = 20) -> list:
    """Return Tiingo's daily rows for one ticker. Retries on HTTP 429 (rate limit) and 5xx errors."""
    http = session or requests
    url = BASE_URL.format(ticker=ticker.lower())
    headers = {"Content-Type": "application/json", "Authorization": f"Token {token}"}

    for attempt in range(1, max_retries + 1):
        response = http.get(url, params=build_params(start_date, end_date), headers=headers, timeout=30)
        if response.status_code == 200:
            return response.json()
        if response.status_code in (429, 500, 502, 503, 504) and attempt < max_retries:
            time.sleep(backoff_seconds * attempt)
            continue
        # 404 = unknown ticker, 401 = bad token, anything else = give up
        raise RuntimeError(f"{ticker}: HTTP {response.status_code} - {response.text[:200]}")
    raise RuntimeError(f"{ticker}: gave up after {max_retries} attempts")


def to_json_lines(ticker: str, rows: list, fetched_at: datetime = None) -> str:
    """One JSON object per line (newline-delimited JSON), each tagged with its ticker and fetch time.

    Auto Loader reads newline-delimited JSON without extra options, one record per line.
    """
    fetched_at = fetched_at or datetime.now(timezone.utc)
    stamp = fetched_at.isoformat()
    lines = [json.dumps({"ticker": ticker.upper(), "fetched_at": stamp, **row}) for row in rows]
    return "\n".join(lines) + ("\n" if lines else "")

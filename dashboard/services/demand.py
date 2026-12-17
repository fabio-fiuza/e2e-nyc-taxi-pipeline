import json
import os
from datetime import date

from services.snowflake import QUERIES, query

DEFAULT_MONTHS = ",".join(f"2026-{month:02}" for month in range(1, 11))


def demand(start: date, end: date, *, origin=None, destination=None, vendor=None,
           payment=None, rate=None, weekday=None, hour=None, months=None):
    """Return overview, monthly series and heatmap for the same pickup filters."""
    if start > end:
        raise ValueError("Invalid date range")
    if weekday is not None and weekday not in range(1, 8):
        raise ValueError("Expected an ISO weekday from 1 to 7")
    if hour is not None and hour not in range(24):
        raise ValueError("Expected an hour from 0 to 23")
    if months is None:
        months = os.getenv("DASHBOARD_CONFIRMED_MONTHS", DEFAULT_MONTHS).split(",")
    confirmed = sorted({date.fromisoformat(m.strip() + "-01").strftime("%Y-%m") for m in months})
    filters = dict(origin=origin, destination=destination, vendor=vendor, payment=payment,
                   rate=rate, weekday=weekday, hour=None if hour is None else f"{hour:02}")
    params = json.dumps(dict(start_date=start.isoformat(), end_date=end.isoformat(),
                             months=confirmed, **{k: v for k, v in filters.items() if v is not None}))
    base = (QUERIES / "demand_base.sql").read_text()
    return {
        name: query(base + (QUERIES / f"demand_{name}.sql").read_text(), (params,))
        for name in ("overview", "monthly", "heatmap")
    }

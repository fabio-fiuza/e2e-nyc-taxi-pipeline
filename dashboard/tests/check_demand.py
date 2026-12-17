"""Snowflake regression checks for the January–October 2026 reference load."""
from datetime import date

import pandas as pd
import streamlit as st

from services.demand import demand


def check():
    start, end = date(2026, 1, 1), date(2026, 10, 31)
    data = demand(start, end)
    summary = data["overview"].iloc[0]
    monthly = data["monthly"]
    heat = data["heatmap"]
    print(summary.to_dict(), flush=True)
    assert summary.TOTAL_TRIPS == monthly.TOTAL_TRIPS.sum() == 36_257_410
    assert summary.ELIGIBLE_DAYS == 304 and round(float(summary.AVG_DAILY_TRIPS), 2) == 119267.80
    assert summary.PEAK_PICKUP_HOUR == "18" and summary.PEAK_TRIPS == 2_551_808
    assert len(heat) == 168
    assert round((heat.ELIGIBLE_DAYS * heat.AVG_TRIPS_BY_WEEKDAY_HOUR).sum()) == summary.TOTAL_TRIPS
    assert pd.isna(monthly.iloc[0].TRIPS_MOM_PCT)
    assert round(float(monthly.iloc[1].TRIPS_MOM_PCT), 2) == -8.22
    assert round(float(monthly.iloc[1].AVG_DAILY_TRIPS_MOM_PCT), 2) == 1.61

    october = demand(date(2026, 10, 1), end)
    assert round(float(october["monthly"].iloc[0].TRIPS_MOM_PCT), 2) == 12.65
    partial = demand(date(2026, 10, 1), date(2026, 10, 15))
    assert partial["overview"].iloc[0].ELIGIBLE_DAYS == 15
    assert partial["monthly"].filter(like="MOM_PCT").isna().all().all()

    empty = demand(start, end, origin="missing", weekday=1, hour=8)
    row = empty["overview"].iloc[0]
    assert row.TOTAL_TRIPS == row.AVG_DAILY_TRIPS == 0 and pd.isna(row.PEAK_PICKUP_HOUR)
    cells = empty["heatmap"].AVG_TRIPS_BY_WEEKDAY_HOUR
    assert len(cells) == 7 and cells.iloc[0] == 0 and cells.iloc[1:].isna().all()
    assert empty["monthly"].filter(like="MOM_PCT").isna().all().all()

    gap = demand(start, date(2026, 3, 31), months=["2026-01", "2026-03"])
    assert pd.isna(gap["monthly"].iloc[1].TOTAL_TRIPS)
    assert pd.isna(gap["monthly"].iloc[2].TRIPS_MOM_PCT)
    outside = demand(date(2026, 11, 1), date(2026, 11, 30))
    assert pd.isna(outside["overview"].iloc[0].TOTAL_TRIPS)
    print("D01–D06 passed")


if __name__ == "__main__":
    try:
        check()
    finally:
        st.cache_resource.clear()

import streamlit as st

from services.snowflake import QUERIES, query

st.title("Demand Analysis")
if st.sidebar.button("Refresh data"):
    query.clear()

try:
    result = query((QUERIES / "check_marts.sql").read_text())
except Exception:
    st.error("Cannot read MARTS.FCT_TRIPS. Check your Snowflake settings and access.")
    st.stop()

if result.empty:
    st.warning("Connected to Snowflake. No trips available.")
else:
    st.success("Connected to Snowflake · MARTS.FCT_TRIPS is accessible.")

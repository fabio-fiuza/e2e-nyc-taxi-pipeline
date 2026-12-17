import os
from pathlib import Path

import streamlit as st
from streamlit.connections import SnowflakeConnection

QUERIES = Path(__file__).resolve().parents[1] / "queries"
CACHE_TTL = int(os.getenv("DASHBOARD_CACHE_TTL_SECONDS", "86400"))
if CACHE_TTL <= 0:
    raise ValueError("DASHBOARD_CACHE_TTL_SECONDS must be positive")


def get_connection() -> SnowflakeConnection:
    # A published app can use [connections.taxi] with dedicated credentials.
    settings = {}
    if "DBT_SNOWFLAKE_ACCOUNT" in os.environ:
        settings = {
            "account": os.environ["DBT_SNOWFLAKE_ACCOUNT"],
            "user": os.environ["DBT_SNOWFLAKE_USER"],
            "password": os.environ["DBT_ENV_SECRET_SNOWFLAKE_PASSWORD"],
            "role": os.getenv("DASHBOARD_SNOWFLAKE_ROLE") or os.environ["DBT_SNOWFLAKE_ROLE"],
            "database": os.environ["DBT_SNOWFLAKE_DATABASE"],
            "warehouse": os.environ["DBT_SNOWFLAKE_WAREHOUSE"],
            "schema": "MARTS",
            "enable_server_session_keep_alive_auto_detection": True,
        }
    return st.connection("taxi", type=SnowflakeConnection, **settings)


@st.cache_data(ttl=CACHE_TTL, show_spinner=False)
def query(sql: str, params: tuple = ()):
    # Disable the connector's second result cache so manual refresh is effective.
    return get_connection().query(sql, params=params or None, ttl=0)

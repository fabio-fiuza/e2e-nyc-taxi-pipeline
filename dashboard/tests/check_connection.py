"""Run from dashboard/ with uv run --env-file ../.env python -m tests.check_connection."""
import streamlit as st
from streamlit.testing.v1 import AppTest

try:
    app = AppTest.from_file("../app.py", default_timeout=60).run()
    assert not app.exception and app.success, (app.exception, app.error)
    app.sidebar.button[0].click().run()
    assert not app.exception and app.success, (app.exception, app.error)
    print("MARTS connection and refresh passed")
finally:
    st.cache_resource.clear()

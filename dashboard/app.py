import streamlit as st

st.set_page_config(page_title="NYC Yellow Taxi", layout="wide")
st.navigation(
    [st.Page("pages/demand_analysis.py", title="Demand Analysis", default=True)],
    position="sidebar",
).run()

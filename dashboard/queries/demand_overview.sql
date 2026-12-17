-- D01, D02 and D06. One row even without coverage.
, hourly as (
    select hour_id, sum(trips) as volume, count(*) as days
    from grid where in_period
    group by hour_id
),
ranked as (
    select *, max(volume) over () as peak
    from hourly
)
select sum(volume) as total_trips,
    coalesce(max(days), 0) as eligible_days,
    sum(volume) / nullif(max(days), 0) as avg_daily_trips,
    nullif(listagg(iff(volume = peak and peak > 0, hour_id, null), ', ')
        within group (order by hour_id), '') as peak_pickup_hour,
    nullif(max(peak), 0) as peak_trips
from ranked

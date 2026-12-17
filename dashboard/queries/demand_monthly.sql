-- D03 and D04. Preserve missing months and never compare with a truncated baseline.
, months as (
    select distinct date_trunc('month', d.full_date) as month_start
    from dim_dates d cross join bounds b
    where d.full_date between b.first_day and b.last_day
),
monthly as (
    select month_start, sum(trips) as full_volume, count(distinct full_date) as full_days,
        sum(iff(in_period, trips, null)) as total_trips,
        count(distinct iff(in_period, full_date, null)) as eligible_days
    from grid group by month_start
)
select m.month_start, dateadd(month, -1, m.month_start) as previous_month,
    coalesce(a.eligible_days, 0) as eligible_days, a.total_trips,
    a.total_trips / nullif(a.eligible_days, 0) as avg_daily_trips,
    100.0 * (a.total_trips - p.full_volume) / nullif(p.full_volume, 0) as trips_mom_pct,
    100.0 * (a.total_trips * p.full_days - p.full_volume * a.eligible_days)
        / nullif(p.full_volume * a.eligible_days, 0) as avg_daily_trips_mom_pct
from months m cross join bounds b
left join monthly a on a.month_start = m.month_start
left join monthly p on p.month_start = dateadd(month, -1, m.month_start)
    and b.first_day <= m.month_start and b.last_day >= last_day(m.month_start)
order by m.month_start

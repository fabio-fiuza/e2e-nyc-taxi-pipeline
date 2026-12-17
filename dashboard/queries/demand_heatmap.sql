-- D05. A weekday absent from the calendar has no average.
select w.weekday, h.hour_id, count(g.full_date) as eligible_days,
    avg(g.trips) as avg_trips_by_weekday_hour
from (select column1 as weekday from values (1),(2),(3),(4),(5),(6),(7)) w
cross join hours h
left join grid g on g.weekday = w.weekday and g.hour_id = h.hour_id and g.in_period
group by w.weekday, h.hour_id
order by w.weekday, h.hour_id

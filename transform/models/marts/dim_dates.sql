-- A duração é positiva, portanto os extremos são o primeiro embarque e o último desembarque.
with bounds as (
    select
        date_trunc('year', min(pickup_at)::date) as first_date,
        dateadd(year, 1, date_trunc('year', max(dropoff_at)::date)) as end_exclusive
    from {{ ref('int_trips_validated') }}
),

calendar as (
    select dateadd(day, d.value::integer, first_date) as full_date
    from bounds,
        lateral flatten(input => array_generate_range(0, datediff(day, first_date, end_exclusive))) d
)

select
    to_char(full_date, 'YYYYMMDD') as date_key,
    full_date,
    year(full_date)::integer as year,
    quarter(full_date)::integer as quarter,
    month(full_date)::integer as month,
    monthname(full_date) as month_name,
    day(full_date)::integer as day,
    dayofweekiso(full_date)::integer as weekday,
    dayname(full_date) as weekday_name,
    dayofweekiso(full_date) >= 6 as is_weekend
from calendar

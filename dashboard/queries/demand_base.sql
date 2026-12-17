-- Shared prefix. The monthly comparison needs full months even outside the selection.
with settings as (
    select parse_json(?) as filters
),
bounds as (
    select filters, filters:start_date::date as first_day, filters:end_date::date as last_day
    from settings
),
calendar as (
    select d.date_key, d.full_date, d.weekday, date_trunc('month', d.full_date) as month_start,
        d.full_date between b.first_day and b.last_day as in_period
    from dim_dates d cross join bounds b
    where d.full_date between dateadd(month, -1, date_trunc('month', b.first_day))
                          and last_day(b.last_day)
      and array_contains(to_char(d.full_date, 'YYYY-MM')::variant, b.filters:months)
      and (b.filters:weekday is null or d.weekday = b.filters:weekday::integer)
),
hours as (
    select h.hour_id
    from dim_hours h cross join bounds b
    where b.filters:hour is null or h.hour_id = b.filters:hour::varchar
),
counts as (
    select f.pickup_date_key, f.pickup_hour_id, count(*) as trips
    from fct_trips f
    join calendar c on c.date_key = f.pickup_date_key
    join hours h on h.hour_id = f.pickup_hour_id
    cross join bounds b
    where (b.filters:origin is null or f.pickup_location_id = b.filters:origin::varchar)
      and (b.filters:destination is null or f.dropoff_location_id = b.filters:destination::varchar)
      and (b.filters:vendor is null or f.vendor_id = b.filters:vendor::varchar)
      and (b.filters:payment is null or f.payment_type_id = b.filters:payment::varchar)
      and (b.filters:rate is null or f.rate_code_id = b.filters:rate::varchar)
    group by 1, 2
),
grid as (
    select c.*, h.hour_id, coalesce(t.trips, 0) as trips
    from calendar c cross join hours h
    left join counts t on t.pickup_date_key = c.date_key and t.pickup_hour_id = h.hour_id
)

with expected as (
    select
        date_from_parts(year(min(pickup_at)), 1, 1) as first_day,
        date_from_parts(year(max(dropoff_at)), 12, 31) as last_day
    from {{ ref('int_trips_validated') }}
),

actual as (
    select
        min(full_date) as first_day,
        max(full_date) as last_day,
        count(*) as days_present,
        count_if(date_key <> to_char(full_date, 'YYYYMMDD')) as bad_keys
    from {{ ref('dim_dates') }}
)

select a.*
from actual a cross join expected e
where a.first_day is distinct from e.first_day
    or a.last_day is distinct from e.last_day
    or a.days_present <> coalesce(datediff(day, e.first_day, e.last_day) + 1, 0)
    or a.bad_keys > 0

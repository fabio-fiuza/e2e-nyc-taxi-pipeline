{% set windows = [5, 15, 30, 60, 180, 360, 720, 1440, 2880, 4320, 10080] %}
-- Uma linha por embarque fora do mês do Parquet. Manter a precisão até a decisão.
with trips as (
    select
        source_month as file_month,
        pickup_at,
        dropoff_at,
        vendor_id,
        payment_type_id,
        passenger_count,
        trip_distance_miles as miles,
        fare_amount as fare_usd,
        total_amount as total_usd
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

outside_month as (
    select
        *,
        dateadd(month, 1, file_month)::timestamp_ntz as next_month,
        pickup_at < file_month as is_early,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us
    from trips
    where date_trunc('month', pickup_at)::date <> file_month
),

measured as (
    select
        *,
        iff(is_early, datediff(microsecond, pickup_at, file_month),
            datediff(microsecond, next_month, pickup_at)) as gap_us,
        iff(duration_us between 60000000 and 10800000000
            and miles > 0 and fare_usd > 0 and total_usd > 0
            and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
            and payment_type_id not in ('3', '4', '6'), true, false) as passes_filters
    from outside_month
),

-- Intervalo semiaberto [início - tolerância, próximo mês + tolerância).
scenarios as (
    select
        *,
        {% for minutes in windows %}
        iff(is_early, gap_us <= {{ minutes * 60000000 }}, gap_us < {{ minutes * 60000000 }})
            as keep_{{ minutes }}m{{ ',' if not loop.last }}
        {% endfor %}
    from measured
)

select
    file_month, pickup_at, dropoff_at, vendor_id, payment_type_id,
    iff(is_early, 'before', 'after') as direction,
    round(gap_us / 60000000, 6) as gap_minutes,
    dropoff_at >= file_month and dropoff_at < next_month as dropoff_in_file_month,
    passes_filters, total_usd,
    pickup_at >= dateadd(day, -{{ var('trip_date_tolerance_days') }}, file_month)
        and pickup_at < dateadd(day, {{ var('trip_date_tolerance_days') }}, next_month)
        as within_tolerance,
    {% for minutes in windows %}
    keep_{{ minutes }}m{{ ',' if not loop.last }}
    {% endfor %}
from scenarios
order by gap_us, file_month, pickup_at

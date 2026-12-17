{% macro trip_contract_violations(relation, audit=false) %}
{% set tolerance = var('trip_date_tolerance_days') %}
with trips as (
    select
        *,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us
    from {{ relation }}
),

checked as (
    select trip_id,
        case
            {% if audit %}
            when pickup_at < dateadd(day, -{{ tolerance }}, source_month)
                or pickup_at >= dateadd(day, {{ tolerance }}, dateadd(month, 1, source_month))
                then 'source_month'
            {% endif %}
            when pickup_date_key <> to_char(pickup_at, 'YYYYMMDD')
                or dropoff_date_key <> to_char(dropoff_at, 'YYYYMMDD')
                or pickup_hour_id <> to_char(pickup_at, 'HH24')
                or dropoff_hour_id <> to_char(dropoff_at, 'HH24') then 'time_keys'
            when duration_us not between 60000000 and 10800000000
                or trip_duration_minutes <> round(duration_us / 60000000, 2) then 'duration'
            when passenger_count not between 1 and 6 then 'passengers'
            when trip_distance_miles is null and (
                pickup_location_id = dropoff_location_id
                or pickup_location_id in ('264', '265') or dropoff_location_id in ('264', '265')
            ) then 'unmeasured_route'
            when trip_distance_miles <= 0 or trip_distance_miles * 3600000000 > 100 * duration_us
                or avg_speed_mph is distinct from
                    round(trip_distance_miles * 3600000000 / nullif(duration_us, 0), 2) then 'speed'
            when fare_amount <= 0 or total_amount <= 0 then 'charges'
            when tip_percentage <> round(100 * tip_amount / nullif(fare_amount, 0), 2) then 'tip'
            when estimated_driver_gross_revenue is distinct from
                iff(fare_amount + tip_amount > total_amount + 0.01, null, fare_amount + tip_amount)
                then 'revenue'
            when total_fees_and_tolls < 0
                {% if audit %}or total_fees_and_tolls < tolls_amount{% endif %}
                or abs(total_amount - fare_amount - tip_amount - total_fees_and_tolls) > 0.01
                then 'fees'
        end as violation
    from trips
)

select * from checked where violation is not null
{% endmacro %}

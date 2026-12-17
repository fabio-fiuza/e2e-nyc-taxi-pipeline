{# População comum à intermediate e às análises 09–14. Preservar a distância da chave e a contagem original. #}
{% macro trip_profile_ctes() %}
{% set tolerance = var('trip_date_tolerance_days') %}
zones as (
    select location_id from {{ ref('stg_nyc_taxi__zones') }}
),

base as (
    select
        t.*,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us,
        case
            when p.location_id is null or d.location_id is null then 'unmapped'
            when p.location_id = '264' or d.location_id = '264' then 'unknown'
            when p.location_id = '265' or d.location_id = '265' then 'outside'
            when p.location_id = d.location_id then 'same'
            else 'different'
        end as zone_pair
    from {{ ref('stg_nyc_taxi__yellow_trips') }} as t
    left join zones as p on p.location_id = t.pickup_location_id
    left join zones as d on d.location_id = t.dropoff_location_id
),

standardized as (
    select *,
        iff(passenger_count between 1 and 6, passenger_count, null) as passengers,
        iff(trip_distance_miles > 0 and trip_distance_miles * 3600000000 <= 100 * duration_us,
            trip_distance_miles, null) as miles
    from base
),

profiled as (
    select *,
        case
            when source_month is null or pickup_at is null
                or pickup_at < dateadd(day, -{{ tolerance }}, source_month)
                or pickup_at >= dateadd(day, {{ tolerance }}, dateadd(month, 1, source_month)) then '01_date'
            when duration_us is null or duration_us not between 60000000 and 10800000000 then '02_duration'
            when trip_distance_miles is null or trip_distance_miles < 0
                or (miles is null and zone_pair <> 'different') then '03_distance'
            when passenger_count < 0 or (passenger_count is null and payment_type_id is distinct from '0')
                then '04_passengers'
            when payment_type_id in ('3','4','6') then '05_payment'
            when fare_amount is null or total_amount is null then '06_missing'
            when fare_amount < 0 or total_amount < 0 then '07_negative'
            when fare_amount = 0 or total_amount = 0 then '08_zero'
            else 'eligible'
        end as status
    from standardized
)
{% endmacro %}

{# Classificar os grupos originais antes de remover linhas. 3C não se aplica a trios. #}
{% macro trip_selection_ctes() %}
{{ trip_profile_ctes() }},

eligible_groups as (
    select *,
        count(*) over (partition by trip_id) as id_rows,
        sum(iff(payment_type_id = '0', 1, 0)) over (partition by trip_id) as id_flex,
        {% set route = 'vendor_id, pickup_at, dropoff_at, pickup_location_id, dropoff_location_id, trip_distance_miles' %}
        count(*) over (partition by {{ route }}) as route_rows,
        sum(iff(payment_type_id = '1', 1, 0)) over (partition by {{ route }}) as cards,
        min(fare_amount) over (partition by {{ route }}) as min_fare,
        max(fare_amount) over (partition by {{ route }}) as max_fare,
        min(total_amount) over (partition by {{ route }}) as min_total,
        max(total_amount) over (partition by {{ route }}) as max_total
    from profiled
    where status = 'eligible'
),

decisions as (
    select *,
        id_rows > 1 and not (id_rows = 2 and id_flex = 1) as unresolved_id,
        case
            when payment_type_id = '0' and id_rows = 2 and id_flex = 1 then '09_same_id'
            when payment_type_id = '0' and route_rows = 2 and cards = 1
                and min_fare = max_fare and min_total <> max_total then '10_flex_card'
            else 'keep'
        end as decision
    from eligible_groups
)
{% endmacro %}

{% macro estimated_driver_gross_revenue() -%}
    case when fare_amount + tip_amount <= total_amount + 0.01
        then fare_amount + tip_amount end
{%- endmacro %}

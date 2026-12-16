-- Cada estratégia acrescenta atributos à anterior. E usa o trip_id da staging.
{% set strategies = {
    'A': 'vendor_id, pickup_at',
    'B': 'vendor_id, pickup_at, dropoff_at',
    'C': 'vendor_id, pickup_at, dropoff_at, pickup_location_id, dropoff_location_id',
    'D': 'vendor_id, pickup_at, dropoff_at, pickup_location_id, dropoff_location_id, trip_distance_miles',
    'E': 'trip_id'
} %}

with trips as (
    select
        trip_id, vendor_id, pickup_at, dropoff_at,
        pickup_location_id, dropoff_location_id, trip_distance_miles,
        payment_type_id, fare_amount, tip_amount, total_amount,
        datediff(microsecond, pickup_at, dropoff_at) between 60000000 and 10800000000
            and trip_distance_miles > 0
            and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
            and fare_amount > 0
            and total_amount > 0
            and payment_type_id not in ('3', '4', '6') as is_valid
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

-- Reagrupar após filtrar permite que grupos maiores se tornem pares.
populations as (
    select 'staging' as population, * from trips
    union all
    select 'valid' as population, * from trips where is_valid
),

population_counts as (
    select population, count(*) as total_rows from populations group by population
),

key_groups as (
    {% for strategy, fields in strategies.items() %}
    select
        population,
        '{{ strategy }}' as strategy,
        count(*) as n,
        sum(iff(payment_type_id = '0', 1, 0)) as flex_rows,
        sum(iff(payment_type_id = '1', 1, 0)) as card_rows,
        min(total_amount) as low_total,
        max(total_amount) as high_total,
        count(total_amount) as known_totals,
        count(trip_distance_miles) as known_distances,
        min(trip_distance_miles) as low_distance,
        max(trip_distance_miles) as high_distance,
        max(fare_amount) - min(fare_amount) as fare_gap,
        sum(iff(payment_type_id = '0', total_amount, -total_amount)) as total_gap,
        sum(iff(payment_type_id = '0', tip_amount, -tip_amount)) as tip_gap
    from populations
    group by population, {{ fields }}
    having count(*) > 1
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

classified as (
    select
        *,
        n = 2 and flex_rows = 1 and card_rows = 1 as flex_card,
        n = 2 and known_totals = 2 and low_total <> high_total as different_total,
        n = 2 and known_distances = 2 and low_distance <> high_distance as different_distance
    from key_groups
)

-- Os cenários em dólares consideram somente pares Flex + cartão com dois totais conhecidos.
select
    population,
    strategy,
    max(total_rows) as row_count,
    max(total_rows) - sum(n - 1) as distinct_keys,
    count(*) as repeated_keys,
    sum(n - 1) as excess_rows,
    sum(iff(n = 2, 1, 0)) as pairs,
    sum(iff(n > 2, 1, 0)) as larger_groups,
    sum(iff(different_distance, 1, 0)) as distance_mismatches,
    sum(iff(different_total, 1, 0)) as total_mismatches,
    sum(iff(n = 2 and low_total < 0 and high_total = -low_total, 1, 0)) as possible_reversals,
    sum(iff(flex_card, 1, 0)) as flex_card_pairs,
    sum(iff(flex_card and different_distance, 1, 0)) as flex_card_distance_mismatches,
    sum(iff(flex_card and different_total, 1, 0)) as flex_card_total_mismatches,
    sum(iff(flex_card and different_total and fare_gap = 0, 1, 0)) as same_fare_diff_total,
    sum(iff(flex_card and different_total and total_gap = tip_gap, 1, 0)) as gap_matches_tip,
    sum(iff(flex_card and known_totals = 2, low_total, 0)) as lower_total_usd,
    sum(iff(flex_card and known_totals = 2, high_total, 0)) as higher_total_usd,
    sum(iff(flex_card and known_totals = 2, total_gap, 0)) as flex_minus_card_usd
from classified
inner join population_counts using (population)
group by population, strategy
order by population, strategy

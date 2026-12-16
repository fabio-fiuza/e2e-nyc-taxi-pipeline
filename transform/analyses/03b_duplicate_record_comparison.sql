-- Comparar apenas chaves com duas ocorrências válidas, uma delas Flex Fare.
{% set components = [
    'fare_amount', 'extra_amount', 'mta_tax_amount', 'tip_amount',
    'tolls_amount', 'improvement_surcharge_amount', 'congestion_surcharge_amount',
    'airport_fee_amount', 'cbd_congestion_fee_amount'
] %}
{% set money = components + ['total_amount', 'residual_usd'] %}
{% set attributes = [
    'vendor_id', 'pickup_at', 'dropoff_at', 'pickup_location_id',
    'dropoff_location_id', 'trip_distance_miles', 'payment_type_id',
    'passenger_count', 'rate_code_id', 'store_and_fwd_flag'
] + money %}

with candidates as (
    select
        *,
        total_amount - ({{ components | join(' + ') }}) as residual_usd
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
    qualify count(*) over (partition by trip_id) = 2
),

-- Mesmos filtros da análise 03. O join exige que ambos os lados sobrevivam.
valid as (
    select *
    from candidates
    where datediff(microsecond, pickup_at, dropoff_at) between 60000000 and 10800000000
        and trip_distance_miles > 0
        and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
        and fare_amount > 0
        and total_amount > 0
        and payment_type_id not in ('3', '4', '6')
),

pairs as (
    select
        p.payment_type_id as other_payment,
        {% for field in attributes %}
        f.{{ field }} as flex_{{ field }},
        p.{{ field }} as other_{{ field }},
        {% endfor %}
        -- Hipótese diagnóstica: o Flex omite a taxa de congestionamento,
        -- e o outro lado já inclui as duas taxas de congestionamento em extra.
        f.residual_usd - p.congestion_surcharge_amount as flex_adjusted_residual_usd,
        p.residual_usd + p.congestion_surcharge_amount
            + p.cbd_congestion_fee_amount as other_adjusted_residual_usd,
        -- Segundo cenário exploratório: trocar a gorjeta Flex e evitar somar aeroporto duas vezes.
        f.residual_usd - p.congestion_surcharge_amount
            + f.tip_amount - p.tip_amount as flex_scenario_residual_usd,
        p.residual_usd + p.congestion_surcharge_amount
            + p.cbd_congestion_fee_amount + p.airport_fee_amount as other_scenario_residual_usd
    from valid as f
    inner join valid as p on f.trip_id = p.trip_id
    where f.payment_type_id = '0' and p.payment_type_id <> '0'
),

-- Uma linha por atributo e recorte. O delta mede o efeito de escolher o outro lado.
comparison as (
    {% for field in attributes + ['adjusted_residual_usd', 'scenario_residual_usd'] %}
    select
        coalesce(other_payment, 'all') as payment_group,
        '{{ field }}' as attribute_name,
        count(*) as pair_count,
        sum(iff(flex_{{ field }} is distinct from other_{{ field }}, 1, 0)) as different_pairs,
        sum(iff(flex_{{ field }} is null, 1, 0)) as flex_nulls,
        sum(iff(other_{{ field }} is null, 1, 0)) as other_nulls,
        {% if field in money or field in ['adjusted_residual_usd', 'scenario_residual_usd'] %}
        sum(flex_{{ field }}) as flex_usd,
        sum(other_{{ field }}) as other_usd,
        sum(other_{{ field }} - flex_{{ field }}) as delta_usd,
        sum(abs(other_{{ field }} - flex_{{ field }})) as abs_delta_usd,
        sum(iff(flex_{{ field }} <> 0, 1, 0)) as flex_nonzero,
        sum(iff(other_{{ field }} <> 0, 1, 0)) as other_nonzero,
        sum(iff(abs(flex_{{ field }}) > 0.01, 1, 0)) as flex_over_cent,
        sum(iff(abs(other_{{ field }}) > 0.01, 1, 0)) as other_over_cent
        {% else %}
        null as flex_usd, null as other_usd, null as delta_usd,
        null as abs_delta_usd, null as flex_nonzero, null as other_nonzero,
        null as flex_over_cent, null as other_over_cent
        {% endif %}
    from pairs
    group by grouping sets ((), (other_payment))
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
)

select * from comparison
order by payment_group, attribute_name

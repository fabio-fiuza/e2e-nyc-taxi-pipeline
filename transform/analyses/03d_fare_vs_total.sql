-- D identifica candidatos. E acrescenta total_amount e F acrescenta fare_amount.
{% set base_key = 'vendor_id, pickup_at, dropoff_at, pickup_location_id, dropoff_location_id, trip_distance_miles' %}
{% set components = [
    'fare_amount', 'extra_amount', 'mta_tax_amount', 'tip_amount',
    'tolls_amount', 'improvement_surcharge_amount', 'congestion_surcharge_amount',
    'airport_fee_amount', 'cbd_congestion_fee_amount'
] %}

-- Uma chave única em D também será única em E e F.
with candidates as (
    select
        *,
        total_amount - ({{ components | join(' + ') }}) as residual,
        datediff(microsecond, pickup_at, dropoff_at) between 60000000 and 10800000000
            and trip_distance_miles > 0
            and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
            and fare_amount > 0 and total_amount > 0
            and payment_type_id not in ('3', '4', '6') as is_valid
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
    qualify count(*) over (partition by {{ base_key }}) > 1
),

populations as (
    select 'staging' as population, * from candidates
    union all
    select 'valid' as population, * from candidates where is_valid
),

-- Agrupar pelos próprios campos para comparar as estratégias sem depender do hash.
key_groups as (
    select
        population,
        case
            when grouping(total_amount) = 0 then 'E'
            when grouping(fare_amount) = 0 then 'F'
            else 'D'
        end as strategy,
        count(*) as n
    from populations
    group by population, {{ base_key }}, grouping sets ((), (total_amount), (fare_amount))
    having count(*) > 1
),

-- Comparar E e F sobre os mesmos pares válidos, sem formar pares artificiais em grupos maiores.
pairs as (
    select
        vendor_id,
        to_char(pickup_at, 'YYYY-MM') as pickup_month,
        listagg(payment_type_id, '+') within group (order by payment_type_id) as payments,
        min(fare_amount) = max(fare_amount) as same_fare,
        min(total_amount) = max(total_amount) as same_total,
        {% for field in components + ['total_amount', 'residual'] %}
        max(iff(payment_type_id = '0', {{ field }}, null)) as flex_{{ field }},
        max(iff(payment_type_id = '1', {{ field }}, null)) as card_{{ field }}{{ ',' if not loop.last }}
        {% endfor %}
    from candidates
    where is_valid
    group by {{ base_key }}
    having count(*) = 2
),

-- Sinal positivo indica que o valor Flex Fare é maior. Repetir os cenários da 03B.
focus as (
    select
        *,
        flex_total_amount - card_total_amount as gap_usd,
        flex_residual - card_congestion_surcharge_amount + flex_tip_amount - card_tip_amount as flex_scenario,
        card_residual + card_congestion_surcharge_amount + card_cbd_congestion_fee_amount
            + card_airport_fee_amount as card_scenario
    from pairs
    where payments = '0+1' and not same_total
),

-- Limitar apenas a distribuição dos valores mais frequentes.
top_gaps as (
    select gap_usd, count(*) as pair_count
    from focus
    group by gap_usd
    qualify row_number() over (order by count(*) desc, gap_usd) <= 10
),

-- As colunas monetárias têm significado apenas no recorte Flex Fare e cartão.
report as (
    select
        'key_' || population as section,
        strategy as category,
        count(*) as group_count,
        sum(n - 1) as excess_rows,
        sum(iff(n > 2, 1, 0)) as larger_groups,
        null as flex_usd, null as card_usd, null as delta_usd
    from key_groups
    group by population, strategy

    union all
    select
        'valid_pairs_' || payments,
        iff(same_total, 'same_total', 'diff_total') || '/' || iff(same_fare, 'same_fare', 'diff_fare'),
        count(*), null, null, null, null, null
    from pairs
    group by payments, same_total, same_fare

    union all
    select
        'focus',
        iff(grouping(vendor_id) = 1, 'all', vendor_id || '/' || pickup_month),
        count(*), null, null, sum(flex_total_amount), sum(card_total_amount), sum(gap_usd)
    from focus
    group by grouping sets ((), (vendor_id, pickup_month))

    union all
    select 'higher', iff(gap_usd > 0, 'flex', 'card'), count(*), null, null,
        sum(flex_total_amount), sum(card_total_amount), sum(gap_usd)
    from focus
    group by iff(gap_usd > 0, 'flex', 'card')

    union all
    select 'top_gap_usd', gap_usd::varchar, pair_count, null, null, null, null, null
    from top_gaps

    {% for field in components %}
    union all
    select 'component_diff', '{{ field }}',
        sum(iff(flex_{{ field }} <> card_{{ field }}, 1, 0)), null, null,
        sum(flex_{{ field }}), sum(card_{{ field }}), sum(flex_{{ field }} - card_{{ field }})
    from focus
    {% endfor %}

    {% for side in ['flex', 'card'] %}
    {% for metric in ['residual', 'scenario'] %}
    union all
    select 'mismatch_over_cent', '{{ side }}_{{ metric }}',
        sum(iff(abs({{ side }}_{{ metric }}) > 0.01, 1, 0)), null, null, null, null, null
    from focus
    {% endfor %}
    {% endfor %}
)

select * from report
order by section, group_count desc, category

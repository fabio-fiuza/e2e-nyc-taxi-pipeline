with
report_duplicates as (
    -- Uma chave repetida identifica candidatos à investigação, sem descartar linhas.
    with repeated as (
        select *
        from {{ ref('stg_nyc_taxi__yellow_trips') }}
        qualify count(*) over (partition by trip_id) > 1
    ),

    -- Simular os filtros da intermediate antes de escolher qualquer registro.
    evaluated as (
        select
            *,
            datediff(microsecond, pickup_at, dropoff_at) between 60000000 and 10800000000
                and trip_distance_miles > 0
                and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
                and fare_amount > 0
                and total_amount > 0
                and payment_type_id not in ('3', '4', '6') as is_valid
        from repeated
    ),

    -- Uma linha por chave evita multiplicar registros no cruzamento com a RAW.
    per_key as (
        select
            trip_id,
            min(vendor_id) as vendor_id,
            min(pickup_at) as pickup_at,
            min(dropoff_at) as dropoff_at,
            min(pickup_location_id) as pickup_location_id,
            min(dropoff_location_id) as dropoff_location_id,
            min(trip_distance_miles) as trip_distance_miles,
            min(total_amount) as total_amount,
            listagg(payment_type_id, '+') within group (order by payment_type_id) as payments,
            count(*) as occurrences,
            sum(iff(is_valid, 1, 0)) as valid_rows,
            sum(iff(is_valid and payment_type_id = '0', 1, 0)) as valid_flex,
            sum(iff(is_valid and passenger_count > 0, 1, 0)) as valid_with_passengers
        from evaluated
        group by trip_id
    ),

    -- Recuperar a origem usando os sete componentes da chave com os casts da staging.
    matched_raw as (
        select k.trip_id, r.* exclude (loaded_at)
        from {{ source('nyc_taxi', 'yellow_tripdata') }} as r
        inner join per_key as k
            on coalesce(r.vendorid::varchar, '-1') = k.vendor_id
            and to_timestamp_ntz(r.tpep_pickup_datetime::integer, 6) = k.pickup_at
            and to_timestamp_ntz(r.tpep_dropoff_datetime::integer, 6) = k.dropoff_at
            and r.pulocationid::varchar = k.pickup_location_id
            and r.dolocationid::varchar = k.dropoff_location_id
            and r.trip_distance::numeric(18, 2) is not distinct from k.trip_distance_miles
            and r.total_amount::numeric(18, 2) is not distinct from k.total_amount
    ),

    -- Comparar todos os campos de negócio, sem os metadados da carga.
    raw_versions as (
        select distinct * exclude (source_filename) from matched_raw
    ),

    raw_counts as (
        select trip_id, count(*) as versions from raw_versions group by trip_id
    ),

    files as (
        select trip_id, count(*) as matched_rows, count(distinct source_filename) as file_count
        from matched_raw
        group by trip_id
    ),

    classified as (
        select
            k.*,
            case
                when coalesce(f.matched_rows, 0) <> k.occurrences then 'unmatched'
                when f.file_count = 1 then 'same_file'
                else 'multiple_files'
            end as file_scope,
            v.versions
        from per_key as k
        left join files as f on f.trip_id = k.trip_id
        left join raw_counts as v on v.trip_id = k.trip_id
    )

    -- A linha geral e os detalhes representam a mesma população.
    select
        iff(grouping(vendor_id) = 1, 'overall', 'detail') as breakdown,
        vendor_id,
        payments,
        file_scope,
        count(*) as repeated_keys,
        sum(occurrences) as involved_rows,
        sum(occurrences - 1) as excess_rows,
        sum(iff(file_scope <> 'unmatched', occurrences - versions, 0)) as exact_raw_excess,
        sum(iff(valid_rows = 0, 1, 0)) as no_valid_keys,
        sum(iff(valid_rows = 1, 1, 0)) as one_valid_keys,
        sum(iff(valid_rows > 1, 1, 0)) as still_repeated_keys,
        sum(iff(valid_rows = 1 and valid_flex = 1, 1, 0)) as only_flex_valid_keys,
        sum(iff(valid_rows > 1 and valid_with_passengers = 1, 1, 0)) as one_known_count_keys,
        sum(iff(valid_rows > 1, (valid_rows - 1) * total_amount, 0)) as potential_excess_usd
    from classified
    group by grouping sets ((), (vendor_id, payments, file_scope))
),

report_attributes as (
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

    -- Reproduzir a comparação histórica com NYS ausente tratada como zero apenas aqui.
    with historical as (
        select * replace (coalesce(congestion_surcharge_amount, 0) as congestion_surcharge_amount)
        from {{ ref('stg_nyc_taxi__yellow_trips') }}
    ),

    candidates as (
        select
            *,
            total_amount - ({{ components | join(' + ') }}) as residual_usd
        from historical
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
),

report_keys as (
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
),

report_fare_vs_total as (
    -- D identifica candidatos. E acrescenta total_amount e F acrescenta fare_amount.
    {% set base_key = 'vendor_id, pickup_at, dropoff_at, pickup_location_id, dropoff_location_id, trip_distance_miles' %}
    {% set components = [
        'fare_amount', 'extra_amount', 'mta_tax_amount', 'tip_amount',
        'tolls_amount', 'improvement_surcharge_amount', 'congestion_surcharge_amount',
        'airport_fee_amount', 'cbd_congestion_fee_amount'
    ] %}

    -- Uma chave única em D também será única em E e F.
    -- Reproduzir a comparação histórica com NYS ausente tratada como zero apenas aqui.
    with historical as (
        select * replace (coalesce(congestion_surcharge_amount, 0) as congestion_surcharge_amount)
        from {{ ref('stg_nyc_taxi__yellow_trips') }}
    ),

    candidates as (
        select
            *,
            total_amount - ({{ components | join(' + ') }}) as residual,
            datediff(microsecond, pickup_at, dropoff_at) between 60000000 and 10800000000
                and trip_distance_miles > 0
                and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
                and fare_amount > 0 and total_amount > 0
                and payment_type_id not in ('3', '4', '6') as is_valid
        from historical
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

    -- Sinal positivo indica que o valor Flex Fare é maior. Repetir os cenários de comparação de atributos.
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
),

final as (
    select 'duplicates' as section, object_construct_keep_null(*) as details from report_duplicates
    union all
    select 'attributes' as section, object_construct_keep_null(*) as details from report_attributes
    union all
    select 'keys' as section, object_construct_keep_null(*) as details from report_keys
    union all
    select 'fare_vs_total' as section, object_construct_keep_null(*) as details from report_fare_vs_total
)

select * from final order by section, to_json(details)

-- Distâncias em milhas. O mês identifica o arquivo de origem.
{% set tolerance = var('trip_date_tolerance_days') %}

with trips as (
    select
        trip_id, payment_type_id, rate_code_id, pickup_location_id, dropoff_location_id, fare_amount,
        source_month,
        vendor_id,
        trip_distance_miles as miles,
        total_amount,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us,
        pickup_at >= dateadd(day, -{{ tolerance }}, source_month)
            and pickup_at < dateadd(day, {{ tolerance }}, dateadd(month, 1, source_month))
            and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
            and fare_amount > 0
            and total_amount > 0
            and payment_type_id not in ('3', '4', '6') as passes_other_filters
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

-- Isolar o efeito da distância após os demais filtros, antes de deduplicar.
distance_base as (
    select
        *,
        passes_other_filters and duration_us between 60000000 and 10800000000 as eligible,
        miles * 3600000000 / nullif(duration_us, 0) as speed_mph
    from trips
)
,
report_distance as (
    select
        case
            when grouping(source_month) = 0 then 'source_month'
            when grouping(vendor_id) = 0 then 'vendor'
            else 'overall'
        end as breakdown,
        source_month,
        vendor_id,
        count(*) as row_count,
        sum(iff(miles is null, 1, 0)) as missing_distance,
        sum(iff(miles < 0, 1, 0)) as negative_distance,
        sum(iff(miles = 0, 1, 0)) as zero_distance,
        sum(iff(miles = 0 and total_amount > 0, 1, 0)) as zero_with_positive_total,
        sum(iff(miles > 0, 1, 0)) as positive_distance,
        round(100 * sum(iff(miles <= 0, 1, 0)) / nullif(count(*), 0), 4) as nonpositive_pct,
        min(miles) as min_miles,
        round(avg(miles), 2) as avg_miles,
        {% for pct in [1, 25, 50, 75, 95, 99] %}
        round(percentile_cont({{ pct / 100 }}) within group (order by miles), 2) as p{{ pct }}_miles,
        {% endfor %}
        max(miles) as max_miles,
        sum(iff(eligible, 1, 0)) as eligible_before_distance,
        sum(iff(eligible and miles <= 0, 1, 0)) as excluded_by_distance,
        sum(iff(eligible and miles <= 0, total_amount, 0)) as excluded_total_usd,
        sum(iff(eligible and miles > 0, 1, 0)) as valid_rows,
        -- Os limites de 100 milhas e 100 mph são apenas diagnósticos.
        sum(iff(miles > 100, 1, 0)) as over_100_miles,
        sum(iff(eligible and miles > 100, 1, 0)) as valid_over_100_miles,
        sum(iff(eligible and miles > 100 and speed_mph > 100, 1, 0)) as long_over_100_mph,
        max(iff(eligible and miles > 0, miles, null)) as max_valid_miles
    from distance_base
    group by grouping sets ((), (source_month), (vendor_id))
),

report_zero_distance as (
    with zero_trips as (
        select * from distance_base where eligible and miles = 0
    ),

    classified as (
        select
            *,
            case
                when pickup_location_id is null or dropoff_location_id is null
                    or pickup_location_id in ('264', '265') or dropoff_location_id in ('264', '265')
                    then 'unknown_or_outside'
                when pickup_location_id = dropoff_location_id then 'same'
                else 'different'
            end as zone_pair,
            case
                when duration_us < 5 * 60000000 then '01-05'
                when duration_us < 15 * 60000000 then '05-15'
                when duration_us < 30 * 60000000 then '15-30'
                when duration_us < 60 * 60000000 then '30-60'
                else '60-180'
            end as duration_band
        from zero_trips
    ),

    -- Conferir se a conversão para duas casas pode produzir zeros na base inteira.
    raw_check as (
        select
            count(*) as raw_cast_zero,
            sum(iff(trip_distance <> 0, 1, 0)) as rounded_to_zero
        from {{ source('nyc_taxi', 'yellow_tripdata') }}
        where trip_distance::numeric(18, 2) = 0
    ),

    summary as (
        select
            case
                when grouping(vendor_id) = 0 and grouping(payment_type_id) = 0 then 'vendor_payment'
                when grouping(vendor_id) = 0 then 'vendor'
                when grouping(payment_type_id) = 0 then 'payment'
                when grouping(rate_code_id) = 0 then 'rate'
                when grouping(zone_pair) = 0 then 'zones'
                when grouping(duration_band) = 0 then 'duration'
                when grouping(source_month) = 0 then 'month'
                else 'overall'
            end as breakdown,
            vendor_id, payment_type_id, rate_code_id, zone_pair, duration_band, source_month,
            count(*) as row_count,
            count(*) - count(distinct trip_id) as excess_rows,
            sum(iff(zone_pair = 'different', 1, 0)) as different_zones,
            round(median(duration_us) / 60000000, 2) as median_minutes,
            round(median(fare_amount), 2) as median_fare_usd,
            round(median(total_amount), 2) as median_total_usd,
            sum(total_amount) as total_usd
        from classified
        group by grouping sets (
            (), (vendor_id), (payment_type_id), (vendor_id, payment_type_id),
            (rate_code_id), (zone_pair), (duration_band), (source_month)
        )
    )

    select
        s.*,
        round(100 * row_count / nullif(sum(row_count) over (partition by breakdown), 0), 2) as pct_rows,
        iff(breakdown = 'overall', raw_cast_zero, null) as all_raw_cast_zero,
        iff(breakdown = 'overall', rounded_to_zero, null) as all_rounded_to_zero
    from summary as s
    cross join raw_check
),

final as (
    select 'distance' as section, object_construct_keep_null(*) as details from report_distance
    union all
    select 'zero_distance' as section, object_construct_keep_null(*) as details from report_zero_distance
)

select * from final order by section, to_json(details)

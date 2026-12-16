-- Antes da deduplicação. Os limites de 100 mi e 100 mph são exploratórios.
{% set tolerance = var('trip_date_tolerance_days') %}

with eligible as (
    select
        trip_id, vendor_id, payment_type_id, pickup_location_id, dropoff_location_id,
        nullif(trip_distance_miles, 0) as miles,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us,
        total_amount
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
    where pickup_at >= dateadd(day, -{{ tolerance }}, source_month)
        and pickup_at < dateadd(day, {{ tolerance }}, dateadd(month, 1, source_month))
        and datediff(microsecond, pickup_at, dropoff_at) between 60000000 and 10800000000
        and (passenger_count > 0 or (passenger_count is null and payment_type_id = '0'))
        and fare_amount > 0 and total_amount > 0
        and payment_type_id not in ('3', '4', '6')
        and (
            trip_distance_miles > 0
            or (
                trip_distance_miles = 0
                and pickup_location_id not in ('264', '265')
                and dropoff_location_id not in ('264', '265')
                and pickup_location_id <> dropoff_location_id
            )
        )
),

measured as (
    select *, miles * 3600000000 / duration_us as mph
    from eligible
),
report_speed as (
    with classified as (
        select
            *,
            case
                when miles is null then 'unavailable'
                when miles > 100 and mph > 100 then 'both'
                when miles > 100 then 'distance_only'
                when mph > 100 then 'speed_only'
                else 'within_bounds'
            end as segment
        from measured
    ),

    final as (
        select
            segment,
            count(*) as row_count,
            round(median(duration_us) / 60000000, 2) as median_minutes,
            round(median(miles), 2) as median_miles,
            max(miles) as max_miles,
            round(median(mph), 2) as median_mph,
            round(max(mph), 2) as max_mph,
            sum(total_amount) as recorded_total
        from classified
        group by segment
    )

    select * from final
),

report_extremes as (
    with classified as (
        select
            *,
            iff(miles > 100, 'both', 'speed_only') as segment,
            vendor_id || '/' || payment_type_id as vendor_payment,
            case
                when duration_us < 300000000 then '01-05'
                when duration_us < 900000000 then '05-15'
                when duration_us < 1800000000 then '15-30'
                when duration_us < 3600000000 then '30-60'
                else '60-180'
            end as minutes_band,
            case
                when pickup_location_id is null or dropoff_location_id is null
                    or pickup_location_id in ('264', '265') or dropoff_location_id in ('264', '265')
                    then 'unknown_or_outside'
                when pickup_location_id = dropoff_location_id then 'same'
                else 'different'
            end as zone_pair,
            coalesce(pickup_location_id, '?') || '->' || coalesce(dropoff_location_id, '?') as route,
            case
                when mph <= 120 then '(100,120]'
                when mph <= 150 then '(120,150]'
                when mph <= 200 then '(150,200]'
                when mph <= 500 then '(200,500]'
                else '>500'
            end as mph_band
        from measured
        where mph > 100
    ),

    summaries as (
        select
            coalesce(segment, 'all') as cohort,
            case
                when grouping(vendor_payment) = 0 then 'vendor/payment'
                when grouping(minutes_band) = 0 then 'minutes'
                when grouping(zone_pair) = 0 then 'zones'
                when grouping(route) = 0 then 'route'
                when grouping(mph_band) = 0 then 'mph'
                else 'total'
            end as breakdown,
            coalesce(vendor_payment, minutes_band, zone_pair, route, mph_band, 'all') as category,
            count(*) as row_count,
            sum(total_amount) as recorded_total,
            round(median(duration_us) / 60000000, 2) as median_minutes,
            round(median(miles), 2) as median_miles,
            round(median(mph), 2) as median_mph
        from classified
        group by grouping sets (
            (), (mph_band), (segment), (segment, vendor_payment),
            (segment, minutes_band), (segment, zone_pair), (segment, route)
        )
    ),

    final as (
        select *
        from summaries
        qualify breakdown <> 'route'
            or row_number() over (partition by cohort, breakdown order by row_count desc, category) <= 5
    )

    select * from final
),

report_route_comparison as (
    with trips as (
        select
            trip_id, vendor_id, pickup_location_id, dropoff_location_id,
            miles, duration_us, total_amount,
            miles * 3600000000 / duration_us as mph,
            count(*) as copies,
            sum(iff(payment_type_id = '0', 1, 0)) as flex_rows,
            sum(iff(payment_type_id = '1', 1, 0)) as card_rows
        from eligible
        where miles is not null
        group by trip_id, vendor_id, pickup_location_id, dropoff_location_id,
            miles, duration_us, total_amount
    ),

    benchmarks as (
        select
            pickup_location_id, dropoff_location_id,
            count(*) as peers,
            median(miles) as typical_miles,
            median(duration_us) as typical_duration,
            median(total_amount) as typical_total
        from trips
        where mph <= 100
            and pickup_location_id not in ('264', '265')
            and dropoff_location_id not in ('264', '265')
        group by pickup_location_id, dropoff_location_id
    ),

    compared as (
        select
            t.*,
            iff(t.miles > 100, 'both', 'speed_only') as segment,
            case
                when t.pickup_location_id is null or t.dropoff_location_id is null
                    or t.pickup_location_id in ('264', '265') or t.dropoff_location_id in ('264', '265')
                    then 'unknown'
                when t.pickup_location_id = t.dropoff_location_id then 'same'
                else 'different'
            end as zones,
            coalesce(b.peers, 0) as peer_count,
            t.miles / b.typical_miles as distance_ratio,
            t.duration_us / b.typical_duration as duration_ratio,
            t.total_amount / b.typical_total as amount_ratio
        from trips as t
        left join benchmarks as b using (pickup_location_id, dropoff_location_id)
        where t.mph > 100
    ),

    -- Limite exploratório de 30 chaves por trajeto. Manter os demais casos na reconciliação.
    final as (
        select
            segment, zones,
            case
                when peer_count = 0 then 'none'
                when peer_count < 30 then '1-29'
                else '30+'
            end as support_band,
            sum(copies) as source_rows,
            count(*) as ids,
            sum(iff(copies > 1, 1, 0)) as repeated_ids,
            sum(iff(copies = 2 and flex_rows = 1 and card_rows = 1, 1, 0)) as flex_card_pairs,
            sum(iff(copies > 1 and vendor_id = '1', 1, 0)) as vendor_1_repeats,
            sum(total_amount * copies) as raw_total,
            sum(total_amount) as id_total,
            round(median(distance_ratio), 2) as median_distance_ratio,
            round(median(duration_ratio), 2) as median_duration_ratio,
            round(median(amount_ratio), 2) as median_amount_ratio,
            sum(iff(distance_ratio > 2, 1, 0)) as over_double_distance,
            sum(iff(duration_ratio < 0.5, 1, 0)) as under_half_duration,
            sum(iff(amount_ratio between 0.5 and 2, 1, 0)) as comparable_amount,
            sum(iff(distance_ratio > 2 and duration_ratio between 0.5 and 2
                and amount_ratio between 0.5 and 2, 1, 0)) as distance_outlier_only
        from compared
        group by segment, zones, support_band
    )

    select * from final
),

final as (
    select 'speed' as section, object_construct_keep_null(*) as details from report_speed
    union all
    select 'extremes' as section, object_construct_keep_null(*) as details from report_extremes
    union all
    select 'route_comparison' as section, object_construct_keep_null(*) as details from report_route_comparison
)

select * from final order by section, to_json(details)

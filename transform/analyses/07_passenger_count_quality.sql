-- Isolar o efeito do filtro de passageiros antes da deduplicação.
{% set tolerance = var('trip_date_tolerance_days') %}

with base as (
    select
        trip_id, source_month, pickup_at, passenger_count, payment_type_id, vendor_id, total_amount, fare_amount,
        trip_distance_miles as miles, pickup_location_id, dropoff_location_id,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us,
        pickup_at >= dateadd(day, -{{ tolerance }}, source_month)
            and pickup_at < dateadd(day, {{ tolerance }}, dateadd(month, 1, source_month)) as in_window
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

classified as (
    select
        *,
        iff(payment_type_id = '0', 'flex', 'other') as modality,
        in_window and duration_us between 60000000 and 10800000000
            and fare_amount > 0 and total_amount > 0
            and payment_type_id not in ('3', '4', '6')
            and (
                (miles > 0 and miles * 3600000000 <= 100 * duration_us)
                or (
                    (miles = 0 or miles * 3600000000 > 100 * duration_us)
                    and pickup_location_id not in ('264', '265')
                    and dropoff_location_id not in ('264', '265')
                    and pickup_location_id <> dropoff_location_id
                )
            ) as other_rules,
        passenger_count > 0
            or (passenger_count is null and payment_type_id = '0') as passenger_rule
    from base
),
report_passengers as (
    select
        iff(grouping(modality) = 1, 'all', modality) as payment_group,
        iff(grouping(vendor_id) = 1, 'all', vendor_id) as vendor_group,
        iff(grouping(passenger_count) = 1, 'all', coalesce(to_varchar(passenger_count), 'null')) as passengers,
        count(*) as staging_rows,
        sum(iff(other_rules, 1, 0)) as before_passenger_filter,
        sum(iff(other_rules and passenger_rule, 1, 0)) as historical_retained_rows,
        sum(iff(other_rules, iff(passenger_rule, 0, 1), 0)) as historical_excluded_rows,
        sum(iff(other_rules, total_amount, 0)) as recorded_before_filter,
        sum(iff(other_rules, iff(passenger_rule, 0, total_amount), 0)) as excluded_total
    from classified
    group by grouping sets ((), (modality, passenger_count), (modality, passenger_count, vendor_id))
),

report_anomalies as (
    with eligible as (
        select
            *,
            count(*) over (partition by trip_id) as copies,
            count_if(passenger_count > 0 or (passenger_count is null and payment_type_id = '0')) over (partition by trip_id) as current_copies
        from classified
        where other_rules
    ),

    profiled as (
        select
            *,
            case when passenger_count = 0 then 'zero'
                when passenger_count > 6 then 'high'
                else '1-6' end as cohort,
            case
                when pickup_location_id is null or dropoff_location_id is null
                    or pickup_location_id in ('264', '265') or dropoff_location_id in ('264', '265')
                    then 'unknown'
                when pickup_location_id = dropoff_location_id then 'same'
                else 'different'
            end as zones,
            iff(miles > 0 and miles * 3600000000 <= 100 * duration_us, miles, null) as valid_miles
        from eligible
        where passenger_count >= 0
    ),

    -- Detalhar os dez casos altos sem agregar viagens distintas.
    labeled as (
        select *,
            iff(cohort = 'high', concat(to_varchar(pickup_at, 'YYYY-MM-DD HH24:MI:SS'),
                ' ', pickup_location_id, '->', dropoff_location_id, ' pax=', passenger_count::varchar,
                ' pay=', payment_type_id, ' ', trip_id), null) as detail
        from profiled
    ),

    final as (
        select
            cohort,
            case
                when grouping(detail) = 0 then 'trip'
                when grouping(source_month) = 0 then 'month/vendor'
                when grouping(payment_type_id) = 0 then 'vendor/payment'
                when grouping(zones) = 0 then 'zones'
                else 'total'
            end as breakdown,
            coalesce(detail, to_char(source_month, 'YYYY-MM') || '/' || vendor_id,
                vendor_id || '/' || payment_type_id, zones, 'all') as category,
            count(*) as row_count,
            sum(iff(copies > 1, 1, 0)) as repeated_rows,
            sum(iff(cohort = 'zero' and current_copies > 0, 1, 0)) as already_present,
            count(valid_miles) as measured,
            round(median(valid_miles), 2) as miles_median,
            round(median(duration_us) / 60000000, 2) as minutes_median,
            round(median(valid_miles * 3600000000 / duration_us), 2) as mph_median,
            median(total_amount) as amount_median,
            sum(total_amount) as recorded_total
        from labeled
        group by grouping sets (
            (cohort), (cohort, zones), (cohort, vendor_id, payment_type_id),
            (cohort, source_month, vendor_id), (cohort, detail)
        )
        having grouping(detail) = 1 or detail is not null
    )

    select * from final
),

final as (
    select 'passengers' as section, object_construct_keep_null(*) as details from report_passengers
    union all
    select 'anomalies' as section, object_construct_keep_null(*) as details from report_anomalies
)

select * from final order by section, to_json(details)

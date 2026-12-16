with
report_calendar as (
    -- A RAW mantém o arquivo de origem. Reproduzir os casts da staging sem juntar por trip_id.
    with trips as (
        select
            try_to_date(regexp_substr(source_filename, '([0-9]{4}-[0-9]{2})[.]parquet$', 1, 1, 'e')
                || '-01', 'YYYY-MM-DD') as file_month,
            to_timestamp_ntz(tpep_pickup_datetime::integer, 6) as pickup_at,
            to_timestamp_ntz(tpep_dropoff_datetime::integer, 6) as dropoff_at,
            trip_distance::numeric(18, 2) > 0
                and (passenger_count > 0 or (passenger_count is null and payment_type = 0))
                and fare_amount::numeric(18, 2) > 0
                and total_amount::numeric(18, 2) > 0
                and coalesce(payment_type, 5) not in (3, 4, 6) as passes_other_filters
        from {{ source('nyc_taxi', 'yellow_tripdata') }}
    ),

    timed as (
        select
            *,
            date_trunc('month', pickup_at)::date as pickup_month,
            datediff(microsecond, pickup_at, dropoff_at) as duration_us
        from trips
    ),

    classified as (
        select
            *,
            duration_us between 60000000 and 10800000000 as valid_duration,
            valid_duration and passes_other_filters as passes_all,
            pickup_month <> file_month as outside_file
        from timed
    )

    -- Ler os três recortes separadamente. O detalhe mostra só embarques fora do mês.
    select
        case
            when grouping(file_month) = 1 then 'overall'
            when grouping(pickup_month) = 1 then 'file'
            else 'outside'
        end as breakdown,
        file_month,
        pickup_month,
        count(*) as row_count,
        sum(iff(duration_us is null, 1, 0)) as missing_time,
        sum(iff(duration_us < 0, 1, 0)) as negative_duration,
        sum(iff(duration_us = 0, 1, 0)) as zero_duration,
        sum(iff(duration_us > 0 and duration_us < 60000000, 1, 0)) as under_one_min,
        sum(iff(duration_us > 10800000000, 1, 0)) as over_180_min,
        sum(iff(valid_duration, 1, 0)) as valid_duration_rows,
        sum(iff(valid_duration and dropoff_at::date > pickup_at::date, 1, 0)) as crosses_midnight,
        sum(iff(valid_duration and date_trunc('month', dropoff_at)::date > pickup_month, 1, 0)) as crosses_month,
        sum(iff(outside_file, 1, 0)) as outside_file_rows,
        sum(iff(passes_all, 1, 0)) as valid_rows,
        sum(iff(passes_all and outside_file, 1, 0)) as valid_outside_file,
        min(iff(passes_all, pickup_at, null)) as first_valid_pickup,
        max(iff(passes_all, dropoff_at, null)) as last_valid_dropoff,
        round(min(duration_us) / 60000000, 2) as min_minutes,
        {% for pct in [1, 25, 50, 75, 95, 99] %}
        round(percentile_cont({{ pct / 100 }}) within group (order by duration_us) / 60000000, 2) as p{{ pct }}_minutes,
        {% endfor %}
        round(max(duration_us) / 60000000, 2) as max_minutes
    from classified
    group by grouping sets ((), (file_month), (file_month, pickup_month))
    having grouping(pickup_month) = 1 or pickup_month <> file_month
),

report_tolerance as (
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
),

final as (
    select 'calendar' as section, object_construct_keep_null(*) as details from report_calendar
    union all
    select 'tolerance' as section, object_construct_keep_null(*) as details from report_tolerance
)

select * from final order by section, to_json(details)

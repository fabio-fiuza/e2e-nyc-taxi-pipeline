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
order by breakdown desc, file_month, pickup_month

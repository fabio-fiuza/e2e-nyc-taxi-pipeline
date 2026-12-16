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
order by breakdown desc, repeated_keys desc

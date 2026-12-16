with trips as (
    select * from {{ source('nyc_taxi', 'yellow_tripdata') }}
),

standardized as (

    select
        coalesce(vendorid::varchar, '-1') as vendor_id,
        coalesce(ratecodeid::varchar, '99') as rate_code_id,
        pulocationid::varchar as pickup_location_id,
        dolocationid::varchar as dropoff_location_id,
        coalesce(payment_type::varchar, '5') as payment_type_id,
        coalesce(lower(trim(store_and_fwd_flag)), 'u') as store_and_fwd_flag,
        passenger_count::integer as passenger_count,
        trip_distance::numeric(18, 2) as trip_distance_miles,
        fare_amount::numeric(18, 2) as fare_amount,
        coalesce(extra, 0)::numeric(18, 2) as extra_amount,
        coalesce(mta_tax, 0)::numeric(18, 2) as mta_tax_amount,
        coalesce(tip_amount, 0)::numeric(18, 2) as tip_amount,
        coalesce(tolls_amount, 0)::numeric(18, 2) as tolls_amount,
        coalesce(improvement_surcharge, 0)::numeric(18, 2) as improvement_surcharge_amount,
        coalesce(congestion_surcharge, 0)::numeric(18, 2) as congestion_surcharge_amount,
        coalesce(airport_fee, 0)::numeric(18, 2) as airport_fee_amount,
        coalesce(cbd_congestion_fee, 0)::numeric(18, 2) as cbd_congestion_fee_amount,
        total_amount::numeric(18, 2) as total_amount,
        -- The Parquet loader stores epoch microseconds inside VARIANT.
        to_timestamp_ntz(tpep_pickup_datetime::integer, 6) as pickup_at,
        to_timestamp_ntz(tpep_dropoff_datetime::integer, 6) as dropoff_at,
        try_to_date(
            regexp_substr(source_filename, '([0-9]{4}-[0-9]{2})[.]parquet$', 1, 1, 'e') || '-01',
            'YYYY-MM-DD'
        ) as source_month

    from trips
),

identified as (
    
    select
        {{ dbt_utils.generate_surrogate_key([
            'vendor_id', 'pickup_at', 'dropoff_at', 'pickup_location_id',
            'dropoff_location_id', 'trip_distance_miles', 'total_amount'
        ]) }} as trip_id,
        standardized.*

    from standardized
)
select * from identified

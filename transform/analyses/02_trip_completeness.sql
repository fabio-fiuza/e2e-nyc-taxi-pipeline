-- Cada par liga o nome na RAW ao nome na staging.
{% set fields = [
    ('vendorid', 'vendor_id'),
    ('ratecodeid', 'rate_code_id'),
    ('pulocationid', 'pickup_location_id'),
    ('dolocationid', 'dropoff_location_id'),
    ('payment_type', 'payment_type_id'),
    ('store_and_fwd_flag', 'store_and_fwd_flag'),
    ('passenger_count', 'passenger_count'),
    ('trip_distance', 'trip_distance_miles'),
    ('fare_amount', 'fare_amount'),
    ('extra', 'extra_amount'),
    ('mta_tax', 'mta_tax_amount'),
    ('tip_amount', 'tip_amount'),
    ('tolls_amount', 'tolls_amount'),
    ('improvement_surcharge', 'improvement_surcharge_amount'),
    ('congestion_surcharge', 'congestion_surcharge_amount'),
    ('airport_fee', 'airport_fee_amount'),
    ('cbd_congestion_fee', 'cbd_congestion_fee_amount'),
    ('total_amount', 'total_amount'),
    ('tpep_pickup_datetime', 'pickup_at'),
    ('tpep_dropoff_datetime', 'dropoff_at')
] %}

-- Agregar antes de transformar colunas em linhas evita multiplicar as corridas.
with column_counts as (
    {% for layer in ['raw', 'staging'] %}
    select
        '{{ layer }}' as layer,
        count(*) as row_count,
        {% for raw, staged in fields %}
        count(*) - count({{ raw if layer == 'raw' else staged }}) as {{ staged }}{{ ',' if not loop.last }}
        {% endfor %}
    from {{ source('nyc_taxi', 'yellow_tripdata') if layer == 'raw' else ref('stg_nyc_taxi__yellow_trips') }}
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
),

by_column as (
    select layer, 'column' as breakdown, lower(field_name) as category, row_count, null_count
    from column_counts
    unpivot (null_count for field_name in (
        {% for raw, staged in fields %}
        {{ staged }}{{ ',' if not loop.last }}
        {% endfor %}
    ))
),

-- A frequência da chave considera a base inteira, antes de separar os pagamentos.
trips as (
    select
        vendor_id,
        to_char(pickup_at, 'YYYY-MM') as pickup_month,
        payment_type_id,
        passenger_count,
        iff(count(*) over (partition by trip_id) = 1, 'unique', 'repeated') as key_status
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

-- Nos recortes abaixo medimos apenas a ausência de passenger_count.
passengers as (
    select
        'staging' as layer,
        case
            when grouping(vendor_id) = 0 then 'vendor'
            when grouping(pickup_month) = 0 then 'month'
            when grouping(key_status) = 0 then 'payment_key_status'
            else 'payment'
        end as breakdown,
        coalesce(vendor_id, pickup_month, payment_type_id || '/' || key_status,
                 payment_type_id, 'unknown') as category,
        count(*) as row_count,
        count(*) - count(passenger_count) as null_count
    from trips
    group by grouping sets (
        (vendor_id), (pickup_month), (payment_type_id), (payment_type_id, key_status)
    )
),

combined as (
    select * from by_column
    union all
    select * from passengers
)

select
    layer, breakdown, category, row_count, null_count,
    round(100.0 * null_count / nullif(row_count, 0), 4) as null_pct
from combined
order by breakdown, category, layer

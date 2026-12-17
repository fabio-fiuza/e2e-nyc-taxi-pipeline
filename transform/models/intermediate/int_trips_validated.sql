-- Os filtros e as prioridades 1B e 3C são compartilhados com as análises 13 e 14.
with {{ trip_selection_ctes() }},

selected as (
    select
        *,
        {{ fees_and_tolls_a_plus() }} as fees_plus
    from decisions
    -- Repetições inesperadas permanecem visíveis para o teste unique.
    where decision = 'keep'
),

final as (
    select
        trip_id,
        vendor_id,
        rate_code_id,
        payment_type_id,
        pickup_location_id,
        dropoff_location_id,
        to_char(pickup_at, 'YYYYMMDD') as pickup_date_key,
        to_char(dropoff_at, 'YYYYMMDD') as dropoff_date_key,
        to_char(pickup_at, 'HH24') as pickup_hour_id,
        to_char(dropoff_at, 'HH24') as dropoff_hour_id,
        source_month,
        pickup_at,
        dropoff_at,
        passengers::integer as passenger_count,
        miles::numeric(18, 2) as trip_distance_miles,
        round(duration_us / 60000000, 2)::numeric(18, 2) as trip_duration_minutes,
        round(miles * 3600000000 / nullif(duration_us, 0), 2)::numeric(18, 2) as avg_speed_mph,
        fare_amount,
        tip_amount,
        round(tip_amount * 100 / nullif(fare_amount, 0), 2)::numeric(18, 2) as tip_percentage,
        tolls_amount,
        {{ reconciled_fees_and_tolls('fees_plus') }} as total_fees_and_tolls,
        ({{ estimated_driver_gross_revenue() }})::numeric(18, 2) as estimated_driver_gross_revenue,
        total_amount
    from selected
)

select * from final

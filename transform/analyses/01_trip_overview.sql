-- Visão da staging antes da limpeza. Cada recorte cobre a mesma população.
with trips as (
    select
        trip_id,
        pickup_at,
        dropoff_at,
        date_trunc('month', pickup_at)::date as pickup_month,
        payment_type_id,
        vendor_id,
        pickup_location_id,
        dropoff_location_id,
        total_amount
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

-- Três agrupamentos independentes: geral, mês de embarque e meio de pagamento.
summary as (
    select
        case
            when grouping(pickup_month) = 0 then 'month'
            when grouping(payment_type_id) = 0 then 'payment'
            else 'overall'
        end as breakdown,
        pickup_month,
        payment_type_id,
        count(*) as row_count,
        count(distinct trip_id) as distinct_trips,
        min(pickup_at) as first_pickup,
        max(pickup_at) as last_pickup,
        min(dropoff_at) as first_dropoff,
        max(dropoff_at) as last_dropoff,
        count(distinct vendor_id) as vendor_count,
        count(distinct pickup_location_id) as pickup_zone_count,
        count(distinct dropoff_location_id) as dropoff_zone_count,
        sum(total_amount) as total_amount_usd
    from trips
    group by grouping sets ((), (pickup_month), (payment_type_id))
),

-- O denominador é sempre o total geral, sem somar os três recortes.
overview as (
    select
        s.breakdown,
        s.pickup_month,
        s.payment_type_id,
        p.payment_type_description,
        s.row_count,
        round(100.0 * s.row_count / nullif(max(iff(s.breakdown = 'overall', s.row_count, null)) over (), 0), 4) as pct_of_rows,
        s.distinct_trips,
        s.first_pickup,
        s.last_pickup,
        s.first_dropoff,
        s.last_dropoff,
        s.vendor_count,
        s.pickup_zone_count,
        s.dropoff_zone_count,
        s.total_amount_usd
    from summary as s
    left join {{ ref('payment_types') }} as p
        on s.payment_type_id = p.payment_type_id
)

select * from overview
order by case breakdown when 'overall' then 1 when 'month' then 2 else 3 end,
    pickup_month, payment_type_id

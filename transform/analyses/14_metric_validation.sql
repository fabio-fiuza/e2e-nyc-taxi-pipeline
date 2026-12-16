-- Métricas após as prioridades 1B e 3C. Preservar a linha escolhida por inteiro.
with {{ trip_selection_ctes() }},

selected as (
    select *, {{ fees_and_tolls_a_plus() }} as fees_plus
    from decisions where decision = 'keep'
),

metrics as (
    select *,
        round(duration_us / 60000000, 2) as trip_duration_minutes,
        round(miles * 3600000000 / duration_us, 2) as avg_speed_mph,
        round(tip_amount * 100 / fare_amount, 2) as tip_percentage,
        {{ estimated_driver_gross_revenue() }} as estimated_driver_gross_revenue,
        {{ reconciled_fees_and_tolls('fees_plus') }} as total_fees_and_tolls
    from selected
),

final as (
    select
        coalesce(payment_type_id, 'all') as payment,
        count(*) as n,
        sum(iff(unresolved_id, 1, 0)) as unresolved_rows,
        sum(total_amount) as total_usd,
        sum(tip_amount) as tips_usd,
        sum(estimated_driver_gross_revenue) as gross_usd,
        sum(total_fees_and_tolls) as fees_usd,
        count(total_fees_and_tolls) as fees_n,
        round(avg(trip_duration_minutes), 2) as mean_minutes,
        round(avg(avg_speed_mph), 2) as mean_mph,
        round(median(tip_percentage), 2) as median_tip_pct,
        round(100.0 * sum(tip_amount) / nullif(sum(fare_amount), 0), 2) as weighted_tip_pct,
        round(100.0 * count(estimated_driver_gross_revenue) / nullif(count(*), 0), 4) as driver_revenue_coverage_pct,
        max(tip_percentage) as max_tip_pct,
        count(miles) as measured_n, count(passengers) as occupancy_n,
        round(100.0 * count(miles) / nullif(count(*), 0), 4) as distance_coverage_pct,
        round(100.0 * count(passengers) / nullif(count(*), 0), 4) as passenger_coverage_pct,
        round({{ fees_coverage_pct() }}, 4) as fees_coverage_pct,
        sum(iff(estimated_driver_gross_revenue is null, 1, 0)) as missing_revenue,
        sum(iff(unresolved_id or trip_id is null or trip_duration_minutes is null
            or trip_duration_minutes not between 1 and 180
            or (miles is null) <> (avg_speed_mph is null)
            or (miles is null and zone_pair <> 'different')
            or miles <= 0 or avg_speed_mph not between 0 and 100
            or passengers not between 1 and 6
            or tip_percentage is null
            or (estimated_driver_gross_revenue is null) <> (fare_amount + tip_amount > total_amount + 0.01)
            or total_fees_and_tolls < 0 or total_fees_and_tolls < tolls_amount
            or abs(total_amount - fare_amount - tip_amount - total_fees_and_tolls) > 0.01,
            1, 0)) as violations
    from metrics
    group by grouping sets ((), (payment_type_id))
)

select * from final order by payment

with {{ trip_profile_ctes() }},

classified as (
    select *,
        iff(status = 'eligible', 'eligible', 'excluded') as population,
        {{ estimated_driver_gross_revenue() }} as estimated_driver_gross_revenue,
        tip_amount * 100 / nullif(fare_amount, 0) as tip_pct
    from profiled
),

final as (
    select
        coalesce(population, 'staging') as cohort,
        coalesce(payment_type_id, 'all') as payment,
        count(*) as n,
        sum(iff(tip_amount < 0, 1, 0)) as negative_tips,
        sum(iff(tip_amount = 0, 1, 0)) as zero_tips,
        sum(iff(tip_amount > 0, 1, 0)) as positive_tips,
        sum(iff(fare_amount > 0 and tip_amount > fare_amount, 1, 0)) as over_100_pct,
        sum(iff(fare_amount > 0 and tip_amount > 5 * fare_amount, 1, 0)) as over_500_pct,
        sum(iff(fare_amount + tip_amount > total_amount, 1, 0)) as gross_over_total,
        count(estimated_driver_gross_revenue) as revenue_n,
        sum(estimated_driver_gross_revenue) as estimated_revenue_usd,
        round(median(iff(fare_amount > 0, tip_pct, null)), 2) as median_tip_pct,
        round(100.0 * sum(tip_amount) / nullif(sum(fare_amount), 0), 2) as weighted_tip_pct,
        sum(tip_amount) as tips_usd,
        sum(iff(fare_amount > 0 and tip_amount > fare_amount, tip_amount, 0)) as extreme_tips_usd,
        max(tip_amount) as max_tip,
        min_by(fare_amount, iff(fare_amount > 0, -tip_pct, null)) as fare_at_max_pct,
        sum(iff(fare_amount > 0 and fare_amount < 1 and tip_amount > fare_amount, 1, 0)) as over_100_low_fare,
        round(max(iff(fare_amount > 0, tip_pct, null)), 2) as max_pct
    from classified
    group by grouping sets ((), (population), (population, payment_type_id))
)

select * from final order by cohort, payment

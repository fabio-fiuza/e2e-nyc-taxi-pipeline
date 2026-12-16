with {{ trip_profile_ctes() }},

final as (
    select
        coalesce(payment_type_id, 'all') as payment,
        coalesce(rate_code_id, 'all') as rate_code,
        count(*) as staging_rows,
        sum(iff(status = '05_payment', 1, 0)) as excluded_by_payment,
        sum(iff(status = 'eligible', 1, 0)) as eligible_rows,
        sum(iff(status = 'eligible', total_amount, 0)) as eligible_usd,
        sum(iff(status = 'eligible' and airport_fee_amount > 0, 1, 0)) as airport_charged,
        sum(iff(status = 'eligible' and airport_fee_amount > 0
            and pickup_location_id not in ('132','138'), 1, 0)) as fee_other_pickup,
        sum(iff(status = 'eligible' and airport_fee_amount = 0
            and pickup_location_id in ('132','138'), 1, 0)) as airport_zero,
        sum(iff(status = 'eligible' and rate_code_id = '2'
            and pickup_location_id <> '132' and dropoff_location_id <> '132', 1, 0)) as jfk_no_endpoint,
        sum(iff(status = 'eligible' and rate_code_id = '3'
            and pickup_location_id <> '1' and dropoff_location_id <> '1', 1, 0)) as ewr_no_endpoint
    from profiled
    group by grouping sets ((), (payment_type_id), (rate_code_id), (payment_type_id, rate_code_id))
)

select * from final order by payment, rate_code

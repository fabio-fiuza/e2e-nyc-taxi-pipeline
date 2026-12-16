with {{ trip_profile_ctes() }},

final as (
    select
        coalesce(zone_pair, 'all') as zone_group,
        count(*) as staging_rows,
        sum(iff(status = 'eligible', 1, 0)) as eligible_rows,
        sum(iff(status = 'eligible' and miles is null, 1, 0)) as unmeasured,
        sum(iff(status = 'eligible' and pickup_location_id = '264', 1, 0)) as pickup_264,
        sum(iff(status = 'eligible' and dropoff_location_id = '264', 1, 0)) as dropoff_264,
        sum(iff(status = 'eligible' and pickup_location_id = '265', 1, 0)) as pickup_265,
        sum(iff(status = 'eligible' and dropoff_location_id = '265', 1, 0)) as dropoff_265,
        sum(iff(status = 'eligible', total_amount, 0)) as eligible_usd
    from profiled
    group by grouping sets ((), (zone_pair))
)

select * from final order by zone_group

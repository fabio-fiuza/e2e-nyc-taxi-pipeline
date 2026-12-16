-- D agrupa candidatos pelos seis atributos. Só E (D + total) reproduz trip_id.
{% set d = 'vendor_id, pickup_at, dropoff_at, pickup_location_id, dropoff_location_id, trip_distance_miles' %}
with {{ trip_profile_ctes() }},

candidates as (
    select *, {{ fees_and_tolls_a_plus() }} as fees_plus
    from profiled
    where status = 'eligible'
    qualify count(*) over (partition by {{ d }}) > 1
),

evaluated as (
    select *, {{ reconciled_fees_and_tolls('fees_plus') }} as fees
    from candidates
),

clusters as (
    select
        iff(grouping(total_amount) = 0, 'E', 'D') as key_type,
        vendor_id,
        count(*) as copies,
        sum(iff(payment_type_id = '0', 1, 0)) as flex,
        min(payment_type_id) as first_payment, max(payment_type_id) as last_payment,
        max(iff(payment_type_id <> '0', payment_type_id, null)) as other_payment,
        min(total_amount) as low_total,
        max(total_amount) as high_total,
        min(fare_amount) = max(fare_amount) as same_fare,
        sum(total_amount) as all_usd,
        sum(iff(payment_type_id = '0', total_amount, 0)) as flex_total,
        sum(iff(payment_type_id = '0', -1, 1) * total_amount) as total_delta,
        sum(iff(payment_type_id = '0', -1, 1) * tip_amount) as tip_delta,
        sum(iff(payment_type_id = '0', -1, 1) * iff(passengers is null, 0, 1)) as occupancy_delta,
        sum(iff(payment_type_id = '0', -1, 1) * iff(fees is null, 0, 1)) as fees_delta
    from evaluated
    group by {{ d }}, grouping sets ((), (total_amount))
    having count(*) > 1
),

classified as (
    select *,
        copies = 2 and flex = 1 as is_pair,
        iff(low_total = high_total, 'same', 'different') as totals,
        iff(copies = 2 and flex = 1, 'flex/' || other_payment, 'review/' || first_payment || '/' || last_payment) as pair_type
    from clusters
),

final as (
    select key_type, vendor_id, totals, pair_type,
        case
            when key_type = 'E' and is_pair then '1B'
            when key_type = 'D' and totals = 'same' then 'covered_by_E'
            when key_type = 'D' and pair_type = 'flex/1' and same_fare then '3C'
            else 'review'
        end as decision,
        sum(flex_total) as flex_total_usd,
        count(*) as clusters_n, sum(copies) as rows_n, max(copies) as largest,
        sum(copies - 1) as surplus, sum(iff(same_fare, 1, 0)) as equal_fares,
        sum(all_usd - high_total) as removed_if_keep_max,
        sum(all_usd - low_total) as removed_if_keep_min,
        sum(iff(is_pair, total_delta, null)) as other_minus_flex_usd,
        sum(iff(is_pair, tip_delta, null)) as other_minus_flex_tips,
        sum(iff(is_pair, occupancy_delta, null)) as gain_occupancy,
        sum(iff(is_pair, fees_delta, null)) as gain_fees
    from classified
    group by key_type, vendor_id, totals, pair_type, decision
)

select * from final order by key_type, totals, vendor_id, pair_type

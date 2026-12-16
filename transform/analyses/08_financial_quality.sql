-- Antes da deduplicação. Resíduo positivo indica total acima da soma.
{% set components = [
    'fare_amount', 'extra_amount', 'mta_tax_amount', 'tip_amount',
    'tolls_amount', 'improvement_surcharge_amount', 'coalesce(congestion_surcharge_amount, 0)',
    'airport_fee_amount', 'cbd_congestion_fee_amount'
] %}
{% set tolerance = var('trip_date_tolerance_days') %}

with base as (
    select
        trip_id, source_month, pickup_at, rate_code_id, tip_amount, tolls_amount,
        {{ fees_and_tolls_a_plus() }} as fees_plus,
        extra_amount, coalesce(congestion_surcharge_amount, 0) as nys, cbd_congestion_fee_amount as cbd,
        mta_tax_amount, improvement_surcharge_amount, airport_fee_amount,
        total_amount - ({{ components | join(" + ") }}) as residual,
        least({{ components[1:] | join(", ") }}) as min_component,
        passenger_count, payment_type_id, vendor_id, total_amount, fare_amount,
        trip_distance_miles as miles, pickup_location_id, dropoff_location_id,
        datediff(microsecond, pickup_at, dropoff_at) as duration_us,
        pickup_at >= dateadd(day, -{{ tolerance }}, source_month)
            and pickup_at < dateadd(day, {{ tolerance }}, dateadd(month, 1, source_month)) as in_window
    from {{ ref('stg_nyc_taxi__yellow_trips') }}
),

classified as (
    select
        *,
        in_window and duration_us between 60000000 and 10800000000
            and (passenger_count >= 0 or (passenger_count is null and payment_type_id = '0'))
            and (
                (miles > 0 and miles * 3600000000 <= 100 * duration_us)
                or (
                    (miles = 0 or miles * 3600000000 > 100 * duration_us)
                    and pickup_location_id not in ('264', '265')
                    and dropoff_location_id not in ('264', '265')
                    and pickup_location_id <> dropoff_location_id
                )
            ) as other_rules
    from base
),

eligible as (
    select *,
        vendor_id = '1' and payment_type_id in ('1', '2') as v1_card_cash,
        total_amount - fare_amount - tip_amount as fees_b
    from classified
    where other_rules and payment_type_id not in ('3', '4', '6')
        and fare_amount > 0 and total_amount > 0
),
report_financial as (
    with screened as (
        select *,
            case
                when not coalesce(other_rules, false) then 'other_rules'
                when payment_type_id in ('3', '4', '6') then 'payment'
                when fare_amount is null or total_amount is null then 'missing'
                when fare_amount < 0 or total_amount < 0 then 'negative'
                when fare_amount = 0 or total_amount = 0 then 'zero'
                else 'eligible'
            end as status
        from classified
    ),

    labeled as (
        select *,
            iff(status = 'eligible', vendor_id || '/' || payment_type_id, null) as vendor_payment,
            case when status = 'eligible' then
                case
                    when abs(residual) <= 0.01 then 'within_cent'
                    when residual in (-3.25, -2.75, -2.50, -0.75, 0.75, 2.50, 2.75, 3.25)
                        then to_varchar(residual)
                    else 'other'
                end
            end as gap,
            case when passenger_count > 6 and status = 'eligible' then
                concat(to_varchar(pickup_at, 'YYYY-MM-DD HH24:MI:SS'), ' rate=', rate_code_id,
                    ' fare=', fare_amount::varchar, ' tip=', tip_amount::varchar,
                    ' tolls=', tolls_amount::varchar)
            end as high_case
        from screened
    ),

    final as (
        select
            case
                when grouping(status) = 0 then 'filter'
                when grouping(vendor_payment) = 0 then 'vendor/payment'
                when grouping(gap) = 0 then 'residual'
                when grouping(high_case) = 0 then 'high_passengers'
                else 'staging'
            end as breakdown,
            coalesce(status, vendor_payment, gap, high_case, 'all') as category,
            count(*) as row_count,
            sum(total_amount) as recorded_total,
            sum(iff(fare_amount is null or total_amount is null, 1, 0)) as missing_amount,
            sum(iff(fare_amount < 0, 1, 0)) as negative_fare,
            sum(iff(total_amount < 0, 1, 0)) as negative_total,
            sum(iff(fare_amount = 0, 1, 0)) as zero_fare,
            sum(iff(total_amount = 0, 1, 0)) as zero_total,
            sum(iff(total_amount < fare_amount, 1, 0)) as below_fare,
            sum(iff(min_component < 0, 1, 0)) as negative_component,
            sum(iff(abs(residual) > 0.01, 1, 0)) as mismatches,
            sum(residual) as net_gap,
            max(abs(residual)) as max_abs_gap,
            max(fare_amount) as max_fare,
            max(total_amount) as max_total
        from labeled
        group by grouping sets ((), (status), (vendor_payment), (gap), (high_case))
        having (grouping(vendor_payment) = 1 or vendor_payment is not null)
            and (grouping(gap) = 1 or gap is not null)
            and (grouping(high_case) = 1 or high_case is not null)
    )

    select * from final
),

report_reconciliation as (
    with patterns as (
        select vendor_id, payment_type_id, residual, nys, cbd,
            extra_amount >= nys + cbd as covers_fees,
            count(*) as n
        from eligible
        group by vendor_id, payment_type_id, residual, nys, cbd, extra_amount >= nys + cbd
    ),

    simulated as (
        select *,
            residual + nys as omit_nys,
            residual + cbd as omit_cbd,
            residual + nys + cbd as omit_both,
            residual - iff(nys = 0, 2.50, 0) as add_nys,
            case
                when payment_type_id = '0' and nys = 0 then residual - 2.50
                when vendor_id = '1' and payment_type_id in ('1','2') and covers_fees
                    then residual + nys + cbd
                else residual
            end as segmented
        from patterns
    ),

    final as (
        select
            coalesce(vendor_id, 'all') as vendor,
            coalesce(payment_type_id, 'all') as payment,
            sum(n) as row_count,
            sum(iff(residual = 2.50, n, 0)) as plus_250,
            sum(iff(residual = -2.50, n, 0)) as minus_250,
            sum(iff(residual = -3.25, n, 0)) as minus_325,
            sum(iff(residual = -0.75, n, 0)) as minus_075,
            sum(iff(nys = 0, n, 0)) as nys_zero,
            sum(iff(nys + cbd > 0 and covers_fees, n, 0)) as extra_covers,
            sum(iff(abs(residual) > 0.01, n, 0)) as initial_errors,
            {% for scenario in ['omit_nys', 'omit_cbd', 'omit_both', 'add_nys', 'segmented'] %}
            sum(iff(abs({{ scenario }}) > 0.01, n, 0)) as {{ scenario }}_errors,
            sum(iff(abs(residual) <= 0.01 and abs({{ scenario }}) > 0.01, n, 0)) as {{ scenario }}_new,
            {% endfor %}
            sum(n * abs(residual)) as initial_abs_usd,
            sum(n * abs(segmented)) as segmented_abs_usd
        from simulated
        group by grouping sets ((), (vendor_id, payment_type_id))
    )

    select * from final
),

report_fees as (
    with raw_flex as (
        select vendorid::varchar as vendor,
            count(*) as raw_rows,
            sum(iff(congestion_surcharge is null, 1, 0)) as nys_null,
            sum(iff(congestion_surcharge = 0, 1, 0)) as nys_zero,
            sum(iff(cbd_congestion_fee is null, 1, 0)) as cbd_null,
            sum(iff(cbd_congestion_fee = 0, 1, 0)) as cbd_zero
        from {{ source('nyc_taxi', 'yellow_tripdata') }}
        where payment_type = 0
        group by vendorid
    ),

    zones as (
        select location_id, borough
        from {{ ref('stg_nyc_taxi__zones') }}
    ),

    fees as (
        select e.*,
            extra_amount + mta_tax_amount + improvement_surcharge_amount + airport_fee_amount
                + tolls_amount + iff(v1_card_cash and extra_amount >= nys + cbd, 0, nys + cbd) as fees_a,
            case when payment_type_id = '0' then
                case
                    when p.location_id is null or d.location_id is null
                        or p.location_id in ('264','265') or d.location_id in ('264','265') then 'unknown'
                    when p.borough = 'manhattan' and d.borough = 'manhattan' then 'both'
                    when p.borough = 'manhattan' then 'pickup'
                    when d.borough = 'manhattan' then 'dropoff'
                    else 'neither'
                end || iff(cbd > 0, '/cbd', '/no_cbd')
            end as flex_geo
        from eligible as e
        left join zones as p on e.pickup_location_id = p.location_id
        left join zones as d on e.dropoff_location_id = d.location_id
    ),

    labeled as (
        select *,
            fees_b - fees_a as gap,
            case when v1_card_cash then to_char(source_month, 'YYYY-MM') end as v1_month,
            case when v1_card_cash and abs(fees_b - fees_a) > 0.01
                then to_varchar(fees_b - fees_a) end as v1_gap,
            case when payment_type_id = '0' then vendor_id end as flex_vendor
        from fees
    ),

    summary as (
        select
            case
                when grouping(v1_month) = 0 then 'v1_month'
                when grouping(v1_gap) = 0 then 'v1_gap'
                when grouping(flex_geo) = 0 then 'flex_geo'
                when grouping(flex_vendor) = 0 then 'flex_vendor'
                when grouping(vendor_id) = 0 then 'vendor_payment'
                else 'all'
            end as breakdown,
            coalesce(v1_month, v1_gap, flex_geo, flex_vendor, vendor_id || '/' || payment_type_id, 'all') as category,
            count(*) as n,
            sum(iff(abs(residual) > 0.01, 1, 0)) as initial_errors,
            sum(iff(abs(gap) > 0.01, 1, 0)) as mismatches,
            sum(iff(abs(residual) <= 0.01 and abs(gap) > 0.01, 1, 0)) as new_errors,
            sum(iff(abs(gap) > 0.01 and airport_fee_amount > 0
                and abs(gap + airport_fee_amount) <= 0.01, 1, 0)) as airport_matches,
            sum(iff(abs(gap) > 0.01 and extra_amount >= nys + cbd + airport_fee_amount
                and airport_fee_amount > 0 and abs(gap + airport_fee_amount) <= 0.01, 1, 0)) as airport_covered,
            sum(iff(abs(fees_b - fees_plus) > 0.01, 1, 0)) as plus_errors,
            sum(iff(abs(gap) <= 0.01 and abs(fees_b - fees_plus) > 0.01, 1, 0)) as plus_new,
            sum(iff(fees_plus < 0, 1, 0)) as negative_plus,
            sum(iff(fees_plus < tolls_amount, 1, 0)) as below_tolls_plus,
            sum(fees_plus) as total_plus,
            sum(abs(fees_b - fees_plus)) as abs_gap_plus,
            sum(iff(abs(gap - 2.50) <= 0.01, 1, 0)) as plus_250,
            sum(iff(fees_a < 0, 1, 0)) as negative_a,
            sum(iff(fees_b < 0, 1, 0)) as negative_b,
            sum(iff(fees_a < tolls_amount, 1, 0)) as below_tolls_a,
            sum(iff(fees_b < tolls_amount, 1, 0)) as below_tolls_b,
            sum(fees_a) as total_a,
            sum(fees_b) as total_b,
            sum(abs(gap)) as abs_gap
        from labeled
        group by grouping sets ((), (vendor_id, payment_type_id), (v1_month), (v1_gap), (flex_geo), (flex_vendor))
        having (grouping(v1_month) = 1 or v1_month is not null)
            and (grouping(v1_gap) = 1 or v1_gap is not null)
            and (grouping(flex_geo) = 1 or flex_geo is not null)
            and (grouping(flex_vendor) = 1 or flex_vendor is not null)
    ),

    final as (
        select s.*, r.raw_rows, r.nys_null, r.nys_zero, r.cbd_null, r.cbd_zero
        from summary as s
        left join raw_flex as r on s.breakdown = 'flex_vendor' and s.category = r.vendor
        qualify breakdown <> 'v1_gap' or row_number() over (partition by breakdown order by n desc, category) <= 10
    )

    select * from final
),

report_exceptions as (
    with assessed as (
        select *,
            vendor_id = '1' and payment_type_id = '1' and rate_code_id = '99'
                and extra_amount = 0.75 and nys = 0.75 and cbd = 0.75
                and airport_fee_amount = 0 as pattern_075,
            {{ reconciled_fees_and_tolls("fees_plus") }} as total_fees_and_tolls,
            fees_b - fees_plus as gap,
            abs(fees_b - fees_plus) > 0.01 as mismatch,
            fees_plus >= 0 and fees_plus >= tolls_amount as plausible
        from eligible
    ),

    profiles as (
        select *,
            iff(payment_type_id = '0', 'flex', 'other') as modality,
            case when v1_card_cash then to_char(source_month, 'YYYY-MM') end as v1_month,
            case when v1_card_cash and mismatch then
                concat(iff(source_month < '2026-07-01'::date, 'before_jul', 'from_jul'),
                    ' gap=', gap::varchar, ' rate=', rate_code_id, ' pay=', payment_type_id,
                    ' extra=', extra_amount::varchar, ' nys=', nys::varchar, ' cbd=', cbd::varchar,
                    ' airport=', airport_fee_amount::varchar)
            end as v1_pattern,
            case when not plausible then
                concat(to_varchar(pickup_at, 'YYYY-MM-DD HH24:MI:SS'), ' vendor=', vendor_id,
                    ' pay=', payment_type_id, ' rate=', rate_code_id,
                    ' fare=', fare_amount::varchar, ' tip=', tip_amount::varchar,
                    ' extra=', extra_amount::varchar, ' mta=', mta_tax_amount::varchar,
                    ' improvement=', improvement_surcharge_amount::varchar, ' tolls=', tolls_amount::varchar,
                    ' nys=', nys::varchar, ' cbd=', cbd::varchar, ' airport=', airport_fee_amount::varchar)
            end as exception_detail
        from assessed
    ),

    summary as (
        select
            case
                when grouping(exception_detail) = 0 then 'exception'
                when grouping(v1_pattern) = 0 then 'v1_pattern'
                when grouping(v1_month) = 0 then 'v1_month'
                when grouping(vendor_id) = 0 then 'vendor'
                when grouping(modality) = 0 then 'modality'
                else 'all'
            end as breakdown,
            coalesce(exception_detail, v1_pattern, v1_month, vendor_id || '/' || modality, modality, 'all') as category,
            count(*) as n,
            sum(iff(mismatch, 1, 0)) as mismatches,
            sum(iff(mismatch and abs(gap + 1.50) <= 0.01, 1, 0)) as minus_150,
            sum(iff(mismatch and gap > 0, 1, 0)) as positive_gaps,
            sum(iff(fees_plus < 0, 1, 0)) as negative_fees,
            sum(iff(fees_plus = 0, 1, 0)) as zero_fees,
            sum(total_amount) as recorded_total,
            sum(fees_plus) as fees_sum,
            sum(gap) as net_gap,
            sum(iff(plausible, 1, 0)) as partial_n,
            sum(iff(plausible, fees_plus, null)) as partial_usd,
            count(total_fees_and_tolls) as reconciled_n,
            sum(total_fees_and_tolls) as reconciled_usd,
            {{ fees_coverage_pct() }} as fees_coverage_pct
        from profiles
        group by grouping sets ((), (modality), (vendor_id, modality), (v1_month), (v1_pattern), (exception_detail))
        having (grouping(v1_month) = 1 or v1_month is not null)
            and (grouping(v1_pattern) = 1 or v1_pattern is not null)
            and (grouping(exception_detail) = 1 or exception_detail is not null)
    ),

    -- Teste de sensibilidade em todos os meses, sem filtrar pelo resíduo.
    targets as (
        select trip_id, mismatch, gap
        from assessed
        where pattern_075
    ),

    flex_keys as (
        select trip_id, count(*) as flex_rows
        from eligible
        where payment_type_id = '0' and vendor_id = '1'
        group by trip_id
    ),

    checks as (
        select
            count(*) as pattern_n,
            sum(iff(t.mismatch, 1, 0)) as pattern_errors,
            sum(iff(abs(t.gap + 1.50) > 0.01, 1, 0)) as after_omission,
            sum(iff(not t.mismatch, 1, 0)) as newly_broken,
            sum(iff(f.flex_rows > 0 and t.mismatch, 1, 0)) as errors_with_flex
        from targets as t
        left join flex_keys as f on t.trip_id = f.trip_id
    ),

    final as (
        select s.*, c.*
        from summary as s
        left join checks as c on s.breakdown = 'all'
        qualify breakdown <> 'v1_pattern' or row_number() over (partition by breakdown order by n desc, category) <= 15
    )

    select * from final
),

final as (
    select 'financial' as section, object_construct_keep_null(*) as details from report_financial
    union all
    select 'reconciliation' as section, object_construct_keep_null(*) as details from report_reconciliation
    union all
    select 'fees' as section, object_construct_keep_null(*) as details from report_fees
    union all
    select 'exceptions' as section, object_construct_keep_null(*) as details from report_exceptions
)

select * from final order by section, to_json(details)

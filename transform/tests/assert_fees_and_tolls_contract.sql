-- Casos sintéticos independentes da carga. Tarifa base 10 e gorjeta 1.
with examples as (
    select
        column1 as scenario, column2 as vendor_id, column3 as payment_type_id,
        column4 as extra_amount, column5 as congestion_surcharge_amount,
        column6 as cbd_congestion_fee_amount, column7 as airport_fee_amount,
        column8 as tolls_amount, column9 as total_amount, column10 as expected,
        10 as fare_amount, 1 as tip_amount, 0 as mta_tax_amount, 0 as improvement_surcharge_amount
    from values
        ('all_in_extra', '1','1', 5.25, 2.50, 0.75, 2, 0, 16.25, 5.25),
        ('airport_separate', '1','2', 3.25, 2.50, 0.75, 2, 0, 16.25, 5.25),
        ('other_vendor', '2','1', 5.25, 2.50, 0.75, 2, 0, 21.50, 10.50),
        ('flex_nys_null', '1','0', 2, null, 0.75, 2, 1, 16.75, 5.75),
        ('flex_mismatch', '2','0', 0, null, 0, 0, 0, 13.50, null),
        ('negative', '1','0', -1, null, 0, 0, 0, 10, null),
        ('below_tolls', '2','1', -1, 0, 0, 0, 2, 12, null),
        ('cent_above', '2','2', 0, 0, 0, 0, 0, 11.01, 0),
        ('cent_below', '2','2', 1, 0, 0, 0, 0, 11.99, 1),
        ('two_cents', '1','1', 1, 0, 0, 0, 0, 12.02, null),
        ('monitor_075', '1','1', 0.75, 0.75, 0.75, 0, 0, 11.75, null)
),

calculated as (
    select *, {{ fees_and_tolls_a_plus() }} as candidate from examples
),

validated as (
    select *, {{ reconciled_fees_and_tolls('candidate') }} as total_fees_and_tolls
    from calculated
),

failures as (
    select scenario from validated where total_fees_and_tolls is distinct from expected
    union all
    select 'coverage' from validated
    having round({{ fees_coverage_pct() }}, 2) is distinct from 54.55
    union all
    select 'empty' from validated where false
    having {{ fees_coverage_pct() }} is not null
)

select * from failures

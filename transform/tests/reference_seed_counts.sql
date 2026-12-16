-- A unique key with accepted values still permits missing codes.
with counts as (
    select 'vendors' as seed_name, count(*) as actual, 5 as expected from {{ ref('vendors') }}
    union all
    select 'rate_codes', count(*), 7 from {{ ref('rate_codes') }}
    union all
    select 'payment_types', count(*), 7 from {{ ref('payment_types') }}
    union all
    select 'hours', count(*), 24 from {{ ref('hours') }}
)
select * from counts where actual <> expected

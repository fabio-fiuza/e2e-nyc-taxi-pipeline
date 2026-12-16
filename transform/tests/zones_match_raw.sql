-- Compare both directions so removals and additions also fail the test.
with seed_zones as (
    select locationid, borough, zone, service_zone from {{ ref('zones') }}
),

raw_zones as (
    select locationid::varchar as locationid, borough, zone, service_zone
    from {{ source('nyc_taxi', 'zones') }}
),

only_seed as (
    select * from seed_zones minus select * from raw_zones
),

only_raw as (
    select * from raw_zones minus select * from seed_zones
)
select * from only_seed
union all
select * from only_raw

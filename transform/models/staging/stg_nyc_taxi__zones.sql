with zones as (
    select * from {{ ref('zones') }}
),

standardized as (

    select
        locationid::varchar as location_id,
        lower(trim(borough)) as borough,
        lower(trim(zone)) as zone,
        coalesce(nullif(lower(trim(service_zone)), 'n/a'), 'unknown') as service_zone

    from zones
)

select * from standardized

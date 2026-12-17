with expected as (
    select count(*) as trips, sum(total_amount) as amount
    from {{ ref('int_trips_validated') }}
),

actual as (
    select count(*) as trips, sum(total_amount) as amount
    from {{ ref('fct_trips') }}
)

select a.trips, a.amount, e.trips as expected_trips, e.amount as expected_amount
from actual a cross join expected e
where a.trips <> e.trips or a.amount is distinct from e.amount

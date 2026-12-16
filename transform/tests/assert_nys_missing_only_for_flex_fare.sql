-- Flex Fare pode informar NYS. Apenas a ausência fora desse grupo viola a regra.
select
    trip_id,
    payment_type_id,
    congestion_surcharge_amount
from {{ ref('stg_nyc_taxi__yellow_trips') }}
where congestion_surcharge_amount is null
    and payment_type_id is distinct from '0'

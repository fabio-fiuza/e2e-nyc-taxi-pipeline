-- Flex Fare pode informar passageiros. Apenas a ausência fora desse grupo viola a regra.
select
    trip_id,
    payment_type_id,
    passenger_count
from {{ ref('stg_nyc_taxi__yellow_trips') }}
where passenger_count is null
    and payment_type_id is distinct from '0'

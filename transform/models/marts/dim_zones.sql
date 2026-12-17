select
    location_id,
    borough,
    zone,
    service_zone
from {{ ref('stg_nyc_taxi__zones') }}

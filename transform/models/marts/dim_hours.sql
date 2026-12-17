select
    hour_id,
    day_period,
    tariff_type
from {{ ref('hours') }}

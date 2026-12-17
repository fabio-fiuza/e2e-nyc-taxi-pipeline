select count(*) as valid_hours
from {{ ref('dim_hours') }}
where regexp_like(hour_id, '([01][0-9]|2[0-3])')
having count(*) <> 24

union all

select count(*)
from {{ ref('dim_hours') }}
having count(*) <> 24

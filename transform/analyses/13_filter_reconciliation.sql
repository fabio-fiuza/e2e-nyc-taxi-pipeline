-- Uma linha por etapa, com exclusões mutuamente exclusivas.
with {{ trip_selection_ctes() }},

steps as (
    select column1 as step from values
        ('01_date'), ('02_duration'), ('03_distance'), ('04_passengers'), ('05_payment'),
        ('06_missing'), ('07_negative'), ('08_zero'), ('09_same_id'), ('10_flex_card'), ('keep')
),

events as (
    select status as step, total_amount, false as unresolved_id
    from profiled where status <> 'eligible'
    union all
    select decision as step, total_amount, unresolved_id
    from decisions
),

losses as (
    select step, count(*) as n, sum(total_amount) as usd,
        sum(iff(unresolved_id, 1, 0)) as conflicts
    from events
    group by step
),

running as (
    select s.step, coalesce(l.n, 0) as excluded_rows, coalesce(l.usd, 0) as excluded_usd,
        sum(coalesce(l.n, 0)) over (order by s.step desc rows unbounded preceding) as including_step_n,
        sum(coalesce(l.usd, 0)) over (order by s.step desc rows unbounded preceding) as including_step_usd,
        sum(l.conflicts) over () as unresolved_rows
    from steps as s
    left join losses as l on s.step = l.step
),

final as (
    select step, excluded_rows, excluded_usd,
        including_step_n - excluded_rows as remaining_rows,
        including_step_usd - excluded_usd as remaining_usd, unresolved_rows
    from running where step <> 'keep'
)

select * from final order by step

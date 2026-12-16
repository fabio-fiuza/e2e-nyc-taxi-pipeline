{# A+ da 08. A taxa estadual ausente não acrescenta valor à soma observada. #}
{% macro fees_and_tolls_a_plus() -%}
    {% set congestion = '(coalesce(congestion_surcharge_amount, 0) + cbd_congestion_fee_amount)' %}
    (
        extra_amount + mta_tax_amount + tolls_amount + improvement_surcharge_amount
        + case
            when vendor_id = '1' and payment_type_id in ('1', '2')
                and extra_amount >= {{ congestion }}
                then iff(airport_fee_amount > 0 and extra_amount >= {{ congestion }} + airport_fee_amount,
                    0, airport_fee_amount)
            else {{ congestion }} + airport_fee_amount
        end
    )
{%- endmacro %}

{# Estratégia 4. Manter a linha, inclusive quando a métrica for desconhecida. #}
{% macro reconciled_fees_and_tolls(candidate) -%}
    case
        when {{ candidate }} >= 0
            and {{ candidate }} >= tolls_amount
            and abs(total_amount - fare_amount - tip_amount - {{ candidate }}) <= 0.01
        then {{ candidate }}
    end::numeric(18, 2)
{%- endmacro %}

{% macro fees_coverage_pct() -%}
    100.0 * count(total_fees_and_tolls) / nullif(count(*), 0)
{%- endmacro %}

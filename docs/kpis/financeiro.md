# Indicadores financeiros de Yellow Taxi

**Proposta para o Streamlit.** Aplicar os [filtros de demanda](demanda.md#regras-compartilhadas) à mesma população de embarques, com uma linha por corrida. Os valores são em dólares americanos. Gorjetas em dinheiro ficam fora dos valores registrados.

## Perguntas e contratos propostos

| ID | Pergunta | KPI | Cálculo |
| --- | --- | --- | --- |
| F01 | Quanto foi registrado como cobrança aos passageiros? | `total_trip_amount_usd` | Soma de `total_amount` de todas as corridas. |
| F02 | Quanto corresponde à receita bruta estimada dos motoristas? | `estimated_driver_gross_revenue_usd` | Soma das estimativas válidas de tarifa mais gorjeta registrada conforme regra 2.2C. Não representa repasse efetivo nem lucro. |
| F03 | Quanto o passageiro paga em média por corrida? | `avg_ticket_usd` | Média de `total_amount`, incluindo adicionais e gorjetas registradas. |
| F04 | Qual a tarifa base média? | `avg_fare_usd` | Média de `fare_amount` por corrida. |
| F05 | Quanto de receita bruta estimada foi gerado por milha com passageiro? | `driver_revenue_per_mile_usd` | Soma da receita estimada dividida pela soma das milhas nas mesmas viagens com receita conhecida e distância positiva. |
| F06 | Quanto foi possível conciliar em taxas e pedágios? | `fees_and_tolls_usd` | Soma dos valores publicados de `total_fees_and_tolls` conforme [A+ e estratégia 4](../data-quality/trip-data-profiling.md#contrato-financeiro-aprovado). |

## Interpretação e casos de teste

- Aplicar as restrições de F02, F05 e F06 apenas à respectiva métrica. Preservar Flex Fare no conjunto geral. Manter zeros válidos e ignorar nulos. Sem valores elegíveis, exibir indisponível. Arredondar apenas na apresentação para duas casas.
- Ao lado de F02 e F06, mostrar `driver_revenue_coverage_pct` e `fees_coverage_pct`. Para F05, propor `revenue_per_mile_coverage_pct` com as duas condições simultâneas. Cada cobertura equivale a 100 vezes o número de corridas elegíveis dividido por todas as corridas do recorte. Com corridas e nenhuma elegível, mostrar 0%. Sem corridas, retornar nulo.
- Recalcular razões e médias em cada recorte, inclusive por fornecedor e pagamento. Para viagens de 1 e 9 milhas com receitas de US$ 10 e US$ 18, F05 deve retornar US$ 2,80 por milha. Uma terceira corrida sem distância e com receita válida aumenta F02, mantém F05 e reduz a cobertura conjunta para 66,67%.
- F02 e F06 têm populações diferentes. Evitar gráficos que decomponham F01 pela soma desses indicadores. Para analisar conciliação, selecionar viagens com ambos os valores conhecidos e comparar com F01 no mesmo subconjunto, respeitando a tolerância de um centavo por corrida.

## Referência de janeiro a outubro de 2026

Consulta sobre 36.257.410 embarques. Os resultados podem mudar com novas cargas.

| Indicador | Resultado | Cobertura de registros |
| --- | ---: | ---: |
| F01 | US$ 1.113.572.518,66 | 100% |
| F02 | US$ 891.875.188,70 | 99,93% |
| F03 | US$ 30,71 | 100% |
| F04 | US$ 21,77 | 100% |
| F05 | US$ 6,90/milha | 97,40% |
| F06 | US$ 162.758.662,19 | 75,65% |

Em Flex Fare, só 989.995 das 9.788.392 viagens têm taxas conciliadas (10,11%). A cobertura mede a parcela das corridas com informação disponível. Ela não permite estimar o percentual do dinheiro recuperado.

### Consulta de reprodução no Snowflake

```sql
with trips as (
    select
        total_amount,
        fare_amount,
        total_fees_and_tolls,
        estimated_driver_gross_revenue as revenue,
        trip_distance_miles as miles,
        estimated_driver_gross_revenue is not null and trip_distance_miles > 0 as eligible
    from NYC_TAXI_DB.MARTS.FCT_TRIPS
    where pickup_date_key between '20260101' and '20261031'
)
select
    count(*) as trips,
    sum(total_amount) as total_trip_amount_usd,
    sum(revenue) as estimated_driver_gross_revenue_usd,
    avg(total_amount) as avg_ticket_usd,
    avg(fare_amount) as avg_fare_usd,
    sum(iff(eligible, revenue, null)) / nullif(sum(iff(eligible, miles, null)), 0) as driver_revenue_per_mile_usd,
    sum(total_fees_and_tolls) as fees_and_tolls_usd,
    100.0 * count(revenue) / nullif(count(*), 0) as driver_revenue_coverage_pct,
    100.0 * count(total_fees_and_tolls) / nullif(count(*), 0) as fees_coverage_pct,
    100.0 * count(iff(eligible, 1, null)) / nullif(count(*), 0) as revenue_per_mile_coverage_pct
from trips
```

# Qualidade dos dados de Yellow Taxi

Arquivos de janeiro a outubro de 2026. A tabela [int_trips_validated](../../transform/models/intermediate/int_trips_validated.sql) mantém **36.257.436 registros** e **US$ 1.113.573.295,23** em `total_amount`. As consultas são de leitura. A staging preserva as ocorrências originais.

## Decisões de negócio

| Tema | Decisão | Por quê | Como aplicar |
| --- | --- | --- | --- |
| Identificador | Manter um único `trip_id` | Totais diferentes podem representar cobranças distintas. | Gerar a chave na staging com fornecedor, horários, zonas, distância e total. Não recalcular após o saneamento. |
| Tempo | Aceitar duração de 1 a 180 minutos e tolerância de sete dias | Há embarques legítimos perto das bordas do mês e datas muito afastadas. | Usar o mês do arquivo, incluir o início menos sete dias e excluir o mês seguinte mais sete dias. Permitir virada de ano. |
| Distância e velocidade | Preservar viagens plausíveis com distância indisponível | Zonas distintas sugerem deslocamento mesmo com milhas inconsistentes. | Excluir negativos. Para zero ou velocidade acima de 100 mph, exigir zonas distintas e identificadas, exceto 264 e 265. Anular distância e velocidade juntas. Comparar antes de arredondar. |
| Passageiros | Preservar a viagem quando só a ocupação é duvidosa | Viagens com zero passageiros têm duração e valores semelhantes aos das demais. | Excluir negativos. Na intermediate, converter zero e valores acima de seis em nulo. Na staging, aceitar nulos originais de passageiros e da taxa estadual NYS apenas em Flex Fare. |
| Pagamento e valores | Excluir cobranças inválidas antes de deduplicar | Disputas, anulações e valores não positivos distorcem os indicadores. | Remover pagamentos 3, 4 e 6 e linhas com tarifa base ou total nulo, zero ou negativo. |
| Mesmo ID — 1B | Manter a ocorrência não Flex Fare | Nos 87.953 pares, o total coincide e a outra linha melhora a cobertura de passageiros e taxas. | Para exatamente duas ocorrências do ID com uma Flex Fare, manter a outra inteira. Sinalizar repetições inesperadas. |
| Totais diferentes — 3C | Priorizar cartão no par Flex Fare/cartão | A tarifa coincide e o cartão tem melhor conciliação financeira no conjunto. | Antes de remover linhas, exigir exatamente duas ocorrências com mesmo fornecedor, horários, zonas, distância original e tarifa base. Manter a linha de cartão. |
| Gorjetas — 2.1D | Preservar o valor e o percentual sem teto | Uma tarifa de US$ 0,01 gerou um percentual de 1.200.000%. | Usar a mediana dos percentuais e a razão entre gorjetas e tarifas acumuladas por pagamento. Zero em dinheiro não comprova ausência de gorjeta. |
| Receita estimada — 2.2C | Anular somente a estimativa inconsistente | A tarifa mais gorjeta pode superar a cobrança registrada. | Usar `estimated_driver_gross_revenue = fare_amount + tip_amount` até um centavo acima do total. Acima disso, retornar nulo. |
| Taxas e pedágios — A+ e estratégia 4 | Publicar apenas valores conciliados | O fornecedor 1 pode incluir taxas em extra. A taxa NYS está ausente no Flex Fare da carga. | Aplicar a [fórmula A+](../../transform/macros/fees_and_tolls.sql) e validar em todas as modalidades. Manter a viagem se a métrica for nula. |

**Limite da deduplicação.** A preferência pelo cartão é uma regra analítica. Os arquivos não confirmam qual cobrança foi liquidada. Permanecem separados 16.036 pares de totais diferentes fora de 3C, incluindo 16.034 Flex Fare/Flex Fare. Não combinar atributos de duas linhas.

### Contrato financeiro aprovado

Somar extra, MTA, pedágios, melhoria, NYS, aeroporto e CBD. Usar zero para NYS ausente somente na soma. Para cartão ou dinheiro do fornecedor 1, omitir NYS e CBD separadas quando extra cobrir ambas. Omitir também a taxa positiva de aeroporto se extra cobrir as três.

Publicar `total_fees_and_tolls` se o resultado for não negativo, cobrir os pedágios e diferir de `total_amount - fare_amount - tip_amount` em até US$ 0,01. Usar os valores originais nessa verificação. Monitorar o padrão de US$ 0,75 sem correção adicional.

## Reconciliação da intermediate

| Etapa | Linhas retiradas | Linhas restantes | Total registrado (US$) |
| --- | ---: | ---: | ---: |
| Staging | — | 37.945.493 | 1.157.253.920,15 |
| Filtros de validade | 1.302.671 | 36.642.822 | 1.124.769.152,37 |
| Mesmo ID (1B) | 87.953 | 36.554.869 | 1.122.430.024,46 |
| Totais diferentes (3C) | 297.433 | 36.257.436 | 1.113.573.295,23 |

Em 17/12/2026, a tabela materializada reproduziu o volume e o valor das consultas 13 e 14, além das quatro coberturas da 14. A 14 não encontrou IDs repetidos fora do padrão nem violações dos contratos verificados. As exclusões medem o efeito das regras sobre os registros disponíveis.

| Indicador | Cobertura | Campo disponível |
| --- | ---: | --- |
| `distance_coverage_pct` | 97,47% | `trip_distance_miles` |
| `passenger_coverage_pct` | 72,71% | `passenger_count` |
| `fees_coverage_pct` | 75,65% | `total_fees_and_tolls` |
| `driver_revenue_coverage_pct` | 99,93% | `estimated_driver_gross_revenue` |

Calcular cada cobertura como `100.0 * count(campo) / nullif(count(*), 0)` por recorte após deduplicar. Incluir zeros informados. As 24.372 receitas estimadas ausentes pertencem ao Flex Fare. A mediana de gorjetas foi 18,07% e o percentual ponderado foi 13,07%.

## Roteiro de profiling

| Etapa | Consulta | Etapa | Consulta |
| --- | --- | --- | --- |
| 01 | [Volume e períodos](../../transform/analyses/01_trip_overview.sql) | 08 | [Reconciliação financeira](../../transform/analyses/08_financial_quality.sql) |
| 02 | [Completude](../../transform/analyses/02_trip_completeness.sql) | 09 | [Gorjetas](../../transform/analyses/09_tip_quality.sql) |
| 03 | [Chaves e duplicidades](../../transform/analyses/03_trip_duplicates.sql) | 10 | [Zonas](../../transform/analyses/10_zone_quality.sql) |
| 04 | [Duração e tolerância](../../transform/analyses/04_trip_temporal_quality.sql) | 11 | [Pagamentos e tarifas](../../transform/analyses/11_payment_rate_quality.sql) |
| 05 | [Distâncias e zeros](../../transform/analyses/05_trip_distance_quality.sql) | 12 | [Pares e prioridades](../../transform/analyses/12_duplicate_scenarios.sql) |
| 06 | [Velocidades e trajetos](../../transform/analyses/06_distance_speed_extremes.sql) | 13 | [Impacto dos filtros](../../transform/analyses/13_filter_reconciliation.sql) |
| 07 | [Ocupação](../../transform/analyses/07_passenger_count_quality.sql) | 14 | [Métricas e cobertura](../../transform/analyses/14_metric_validation.sql) |

Em `transform/`, troque o seletor pelo nome do arquivo sem a extensão. As consultas 03 a 08 agrupam os diagnósticos históricos em `section` e `details`. Para os números após todas as decisões, use 13 e 14.

```sh
uv run --env-file ../.env dbt show --select 14_metric_validation --limit -1 --output json
```

Referências usadas nas decisões incluem o [dicionário da TLC](https://www.nyc.gov/assets/tlc/downloads/pdf/data_dictionary_trip_records_yellow.pdf), as [tarifas oficiais](https://www.nyc.gov/site/tlc/passengers/taxi-fare.page), a [capacidade dos táxis](https://portal.311.nyc.gov/article/?kanumber=KA-01245) e a [reconciliação por fornecedor da Keboola](https://www.keboola.com/blog/data-quality-checks).

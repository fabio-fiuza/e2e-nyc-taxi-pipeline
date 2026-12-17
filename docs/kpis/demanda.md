# Demanda de Yellow Taxi

**Contratos aprovados para o Streamlit.** Demanda observada significa corridas realizadas e validadas. Os dados não medem solicitações sem atendimento, tempo de espera ou falta de táxis.

## Perguntas e contratos

| ID | Pergunta de negócio | KPI | Cálculo e unidade |
| --- | --- | --- | --- |
| D01 | Quantas corridas começaram no período? | `total_trips` | `count(*)` na fato filtrada, em corridas. |
| D02 | Quantas corridas ocorrem em um dia típico do recorte, em média? | `avg_daily_trips` | Total dividido pelo número de datas elegíveis, em corridas por dia. |
| D03 | Quanto mudou o volume em relação ao mês anterior? | `trips_mom_pct` | Variação percentual do total mensal. |
| D04 | O ritmo diário mudou mesmo considerando a duração dos meses? | `avg_daily_trips_mom_pct` | Variação percentual da média diária mensal. |
| D05 | Em quais dias da semana e horas há mais embarques? | `avg_trips_by_weekday_hour` | Para cada par dia da semana e hora, dividir os embarques pelo número de ocorrências desse dia da semana no recorte. Unidade de corridas por faixa de uma hora por dia elegível. |
| D06 | Qual faixa horária concentra mais embarques? | `peak_pickup_hour` | Agrupar o total por hora local entre as horas selecionadas. Retornar todas as horas empatadas no maior volume positivo e o volume de cada uma. |

## Regras compartilhadas

- **Grão.** Uma linha por `trip_id` em `NYC_TAXI_DB.MARTS.FCT_TRIPS`. Incluir Flex Fare e corridas com medidas nulas. Preservar a contagem ao juntar dimensões. Usar a chave de origem para filtros de embarque e a de destino para desembarque.
- **Tempo.** Usar `pickup_date_key` e `pickup_hour_id` em horário local de Nova York. Uma viagem que atravessa a meia-noite pertence ao dia do embarque. Datas inicial e final inclusivas. A hora 18 cobre [18h, 19h). Com timestamps locais sem fuso, a hora repetida na mudança de horário fica agrupada no mesmo bloco. A matriz mede volume por dia, sem ajuste por tempo de exposição.
- **Cobertura.** Selecionar em `dim_dates` apenas datas de meses com carga confirmada. Manter a lista de meses confirmados como parâmetro explícito do BI até existir um controle de cargas. A presença de uma corrida ou de uma data no calendário não comprova cobertura. A [tolerância de sete dias](../data-quality/trip-data-profiling.md) pode produzir embarques em meses vizinhos. Preservá-los na fato e exibi-los apenas em consulta parcial identificada até confirmar o mês correspondente. Recalcular os indicadores após novas cargas.
- **Filtros.** Construir o calendário elegível antes de filtrar viagens. Período e dia da semana restringem datas. Zona, fornecedor, pagamento, tarifa e hora restringem corridas e preservam o denominador de dias. Para a matriz, cruzar datas elegíveis e horas selecionadas de `dim_hours` e juntar as contagens agregadas por data e hora, preenchendo ausências com zero. Segunda-feira vale 1 e domingo vale 7. Calcular o pico sobre os totais horários, sem somar médias da matriz.
- **Ausências.** Com datas cobertas e nenhuma corrida, retornar zero no volume e na média e deixar o pico nulo. Sem datas elegíveis, retornar nulo e sinalizar ausência de cobertura. Uma célula sem nenhuma ocorrência daquele dia da semana também é nula.
- **Comparação mensal.** Para cada mês exibido, usar `100.0 * (atual - anterior) / nullif(anterior, 0)` com a mesma métrica e os mesmos filtros nos dois meses. Buscar o mês calendário imediatamente anterior, mesmo fora da seleção visual. Exigir cobertura dos dois meses e seleção do mês atual inteiro antes do filtro de dia da semana. Retornar nulo para mês parcial, lacuna, base zero ou média indefinida. Nunca saltar um mês ausente. No cartão, identificar explicitamente o mês final selecionado e seu comparativo. Arredondar só na apresentação, com duas casas para médias e percentuais.

## Conferências no Snowflake

Referência para a carga de janeiro a outubro de 2026, sem filtros adicionais. Os valores poderão mudar com reingestões.

| Verificação | Resultado |
| --- | ---: |
| Corridas válidas na fato | 36.257.436 |
| Embarques em dezembro de 2025 / novembro de 2026 | 4 / 22 |
| Embarques de janeiro a outubro de 2026 | 36.257.410 |
| Média em 304 dias | 119.267,80 |
| Pico das 18h às 19h | 2.551.808 |
| Janeiro / fevereiro | 3.562.582 / 3.269.689 |
| Fevereiro sobre janeiro, volume / média diária | −8,22% / +1,61% |

Janeiro fica sem comparativo porque dezembro não tem carga completa. Em fevereiro, o menor número de dias explica como o volume caiu mesmo com mais viagens por dia.

## Exemplos para testar a implementação

- Em quatro segundas-feiras, se os embarques às 08h forem 10, 0, 20 e 10, a célula deve mostrar 10. Se o filtro de zona remover todas as viagens, a célula deve mostrar zero.
- Se 17h e 18h tiverem 120 viagens cada e nenhuma outra hora superar ou igualar esse valor, mostrar ambas com 120.
- Para uma seleção de 1 a 15 de outubro, mostrar o volume e a média de 15 dias e deixar as duas variações mensais nulas.

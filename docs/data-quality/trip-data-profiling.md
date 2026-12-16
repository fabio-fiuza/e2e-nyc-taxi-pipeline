# Qualidade dos dados de Yellow Taxi

Resultados de 16/12/2026 para dez arquivos de janeiro a outubro de 2026. As consultas leem a base atual e podem produzir resultados diferentes após novas cargas.

## Reprodução

Na pasta `transform/`, com as views e seeds carregadas, execute cada consulta separadamente.

```sh
uv run --env-file ../.env dbt show --select 01_trip_overview --limit -1
uv run --env-file ../.env dbt show --select 02_trip_completeness --limit -1
uv run --env-file ../.env dbt show --select 03_trip_duplicates --limit -1
```

## 01 — Visão geral

A [consulta 01](../../transform/analyses/01_trip_overview.sql) encontrou 37.945.493 registros, 37.856.906 IDs distintos, quatro fornecedores e 262 códigos de zona em cada ponta. A soma bruta de `total_amount` foi US$ 1.157.253.920,15, antes de filtros e correções. Os recortes por pagamento e mês reconciliaram separadamente com o total.

O mês é o do embarque. Há 49 embarques fora do intervalo dos arquivos, dos quais 19 anteriores a janeiro e 30 em novembro. As datas extremas foram 01/01/2001 e 06/11/2026. Investigar antes de definir o calendário.

### Investigação complementar da chave

Consultas exploratórias separadas da análise 01 encontraram 88.587 chaves com duas linhas cada, todas do fornecedor 1. Os excedentes por mês foram 13.545 em julho, 19.245 em agosto, 25.349 em setembro e 30.448 em outubro.

| Combinação de pagamentos | Pares |
| --- | ---: |
| Flex Fare e cartão | 87.947 |
| Flex Fare e dinheiro | 271 |
| Flex Fare e disputa | 190 |
| Flex Fare e cortesia | 170 |
| Flex Fare e desconhecido | 2 |
| Duas disputas | 7 |

Acrescentar o pagamento à chave ou acrescentar passageiros e tarifa deixou sete pares repetidos em cada simulação. Os sete tinham o mesmo hash da linha de staging. Identificar versões distintas do registro não comprova que sejam viagens físicas diferentes.

A simulação anterior, que excluía todos os registros com passageiros nulos, preservou uma linha em 84.397 pares e nenhuma em 4.190. Nenhum par manteve as duas. A decisão é manter os sete campos de `trip_id`, validar antes de deduplicar e reavaliar a unicidade se os filtros mudarem. A causa das repetições permanece em aberto para a análise 03.

## 02 — Completude

A [consulta 02](../../transform/analyses/02_trip_completeness.sql) compara 20 campos de negócio, com nomes padronizados para as duas camadas. O recorte `column` mede nulos SQL por campo. Os demais medem apenas a ausência de `passenger_count` dentro de cada grupo. Zero, texto vazio e códigos desconhecidos não contam como nulos.

| Campo padronizado | Nulos RAW | Nulos staging | Tratamento |
| --- | ---: | ---: | --- |
| passenger_count | 10.231.831 | 10.231.831 | Preservado |
| rate_code_id | 10.231.831 | 0 | 99 |
| store_and_fwd_flag | 10.231.831 | 0 | u |
| airport_fee_amount | 10.231.831 | 0 | 0 |
| congestion_surcharge_amount | 10.231.831 | 0 | 0 |

Os outros 15 campos não apresentaram nulos. O preenchimento na staging não recupera a informação original. Contagens iguais em colunas diferentes não demonstram que os nulos estejam nas mesmas linhas.

### Passageiros por fornecedor e mês de embarque

| Recorte | Registros | Sem contagem de passageiros | % do grupo |
| --- | ---: | ---: | ---: |
| Fornecedor 1 | 6.951.812 | 1.137.343 | 16,36% |
| Fornecedor 2 | 30.455.762 | 9.025.128 | 29,63% |
| Fornecedor 6 | 69.360 | 69.360 | 100,00% |
| Fornecedor 7 | 468.559 | 0 | 0,00% |
| 2026-01 | 3.724.894 | 1.088.058 | 29,21% |
| 2026-02 | 3.399.866 | 1.023.317 | 30,10% |
| 2026-03 | 3.952.443 | 945.748 | 23,93% |
| 2026-04 | 3.831.256 | 799.786 | 20,88% |
| 2026-05 | 4.090.824 | 955.371 | 23,35% |
| 2026-06 | 3.837.239 | 1.013.500 | 26,41% |
| 2026-07 | 3.530.077 | 969.727 | 27,47% |
| 2026-08 | 3.336.741 | 921.181 | 27,61% |
| 2026-09 | 3.876.026 | 1.190.413 | 30,71% |
| 2026-10 | 4.366.078 | 1.324.730 | 30,34% |

Os 49 embarques fora do intervalo não tinham nulos nesse campo. Os totais por mês, fornecedor, pagamento e pagamento por frequência da chave foram reconciliados separadamente.

### Risco de viés na limpeza

Todos os 10.231.831 registros Flex Fare (26,9645% da base) têm passageiros nulos. Os outros pagamentos não apresentaram nulos nesse campo. Em `payment_key_status`, o código 0 se divide em 10.143.251 linhas com chave única e 88.580 com chave repetida. A frequência foi calculada antes de separar os pagamentos.

### Validação na origem

A leitura direta das colunas `payment_type` e `passenger_count` dos dez Parquets da [NYC TLC](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page) com PyArrow encontrou as mesmas contagens por arquivo que a RAW. Em cada arquivo, todos os registros de código 0 tinham contagem ausente. Nenhum outro código apresentou essa ausência. A staging preservou o padrão. O [dicionário oficial](https://www.nyc.gov/assets/tlc/downloads/pdf/data_dictionary_trip_records_yellow.pdf) identifica o código 0 como Flex Fare. A ausência sistemática é uma observação do período e pode mudar.

A [Keboola](https://www.keboola.com/blog/data-quality-checks) encontrou os mesmos 921.181 nulos nas 3.336.716 linhas do arquivo de agosto de 2026. O [estudo de Ajay Uppu](https://builder.aws.com/content/3MLs3Z5jhQBK5J6D26GISuRUxOl/34-million-nyc-taxi-trips-zero-servers-building-an-iceberg-lakehouse-on-aws) também observou nulos associados a Flex Fare em janeiro de 2025.

### Decisão sobre passageiros

Excluir toda contagem ausente eliminaria todas as linhas Flex Fare e todo o fornecedor 6. A staging preserva os valores originais. O [teste de completude](../../transform/tests/assert_passenger_count_missing_only_for_flex_fare.sql) falha se a contagem estiver ausente e o pagamento não for Flex Fare, inclusive se o código também estiver ausente. Uma contagem preenchida em Flex Fare é aceita.

Na futura intermediate, manter contagens positivas em qualquer modalidade e aceitar nulos apenas para Flex Fare, sempre sujeitos aos outros filtros. Excluir zeros e negativos. Preservar o nulo e informar a cobertura dos indicadores de passageiros. A análise 03 mede quantos pares sobrevivem antes da escolha do desempate.

Para testar após cada carga, execute em `transform/`.

```sh
uv run --env-file ../.env dbt test --select assert_passenger_count_missing_only_for_flex_fare
```

## 03 — Repetições de trip_id

A [consulta 03](../../transform/analyses/03_trip_duplicates.sql) seleciona chaves repetidas na staging e recupera os registros RAW pelos sete campos padronizados da chave. A linha `overall` resume os recortes `detail`. Se aparecer `unmatched`, investigar a divergência de contagem com a RAW antes de interpretar a origem. As chaves únicas ficam fora desta análise.

Os 88.587 grupos contêm exatamente duas linhas cada, todas do fornecedor 1. Em cada grupo, ambas vieram do mesmo arquivo. Apenas sete pares são iguais em todos os campos da RAW, excluídos arquivo e horário de carga. São pares de disputas (4+4), descartados pelos filtros. Os demais 88.580 diferem pelo menos no pagamento.

### Simulação com a exceção Flex Fare

| Pagamentos | Nenhuma válida | Uma válida | Duas válidas |
| --- | ---: | ---: | ---: |
| Flex Fare e cartão | 3.100 | 582 | 84.265 |
| Flex Fare e dinheiro | 139 | 2 | 130 |
| Flex Fare e disputa | 169 | 21 | 0 |
| Flex Fare e cortesia | 126 | 44 | 0 |
| Flex Fare e desconhecido | 0 | 0 | 2 |
| Duas disputas | 7 | 0 | 0 |
| Total de chaves | 3.541 | 649 | 84.397 |

Nos 649 pares com uma única linha válida, ela é Flex Fare. Escolher primeiro a linha com passageiros informados perderia essas viagens. Nos 84.397 pares com duas válidas, exatamente uma informa passageiros. Os 84.397 pares equivalem a 0,22% das linhas originais se contarmos um excedente por par.

Se cada par válido representar uma única corrida, manter ambas as linhas acrescentaria US$ 2.229.942,34 à soma de `total_amount`. A consulta calcula esse cenário por chave multiplicando o total comum pelo número de linhas válidas além da primeira. A coincidência dos sete atributos não comprova identidade física.

**Proposta para a intermediate.** Aplicar os filtros primeiro. Para pares Flex Fare com outra forma de pagamento, avaliar a preferência pela linha válida com passageiros informados e preservar a indicação de Flex Fare separadamente. Examinar divergências de tarifas e gorjetas antes de aprovar o critério. A consulta não aplica desempate nem altera dados.

## 03B — Comparação dos registros válidos

Execute a [análise 03B](../../transform/analyses/03b_duplicate_record_comparison.sql) em `transform/`.

```sh
uv run --env-file ../.env dbt show --select 03b_duplicate_record_comparison --limit -1
```

A consulta limita a origem a chaves com duas linhas, aplica os filtros da 03 e junta Flex Fare ao outro registro válido. A amostra cobre os 84.397 pares restantes na 03. As categorias de `payment_group` são cartão (1, 84.265 pares), dinheiro (2, 130) e desconhecido (5, 2). A categoria `all` já soma esses grupos. Cada atributo descreve a mesma população. A consulta não cobre trios ou pares sem Flex Fare.

Os sete campos da chave coincidem por construção. A tarifa base, os pedágios e a taxa CBD também coincidem. O lado Flex Fare tem passageiros nulos em todos os pares. O outro lado informa passageiros em todos. O indicador de transmissão diverge em 84.397 pares e o código tarifário em 56.377. Os valores são os da staging, após as substituições de nulos por códigos ou zeros.

| Atributo | Pares divergentes | Diferença em US$ ao escolher o outro lado em vez de Flex Fare |
| --- | ---: | ---: |
| Adicionais | 80.469 | +245.893,25 |
| Congestionamento | 80.403 | +200.868,50 |
| Aeroporto | 3.511 | +7.022,00 |
| Gorjetas | 31 | −112,01 |
| MTA | 17 | +18,50 |
| Melhoria | 17 | −18,50 |
| Total registrado | 0 | 0,00 |

Cada lado soma US$ 2.229.942,34. A comparação do total sozinha não valida a composição da cobrança. O resíduo é o total menos os nove componentes. Os cenários abaixo contam pares com resíduo absoluto acima de um centavo em cada lado.

| Cenário | Flex Fare | Outro registro |
| --- | ---: | ---: |
| Soma dos componentes na staging | 80.404 | 81.347 |
| Somar ao Flex a taxa de congestionamento do outro registro e retirar da soma do outro as duas taxas de congestionamento | 31 | 3.511 |
| Além disso, usar no Flex a gorjeta do outro registro e retirar da soma do outro a taxa de aeroporto | 0 | 0 |

No último cenário o resíduo é exatamente zero em cada registro. A igualdade é compatível com taxas já embutidas em `extra` no segundo registro. A hipótese foi formulada e testada na mesma amostra. Ela não comprova a identidade física das viagens nem autoriza alterar cobranças. Validar em novos meses e com o fornecedor antes de generalizar.

### Referências e decisão pendente

- A [Keboola](https://www.keboola.com/blog/data-quality-checks) sinaliza pares Flex Fare e cartão do fornecedor 1 e separa estornos. Sua chave exclui distância e total, abrangendo também pares com totais diferentes. A confirmação de dupla receita fica com a origem.
- O [KonuTech](https://github.com/KonuTech/sql-playgrounds) demonstra ordenar por ID técnico dentro da chave de negócio. O [projeto de Yashika](https://github.com/yashika07/nyc-taxi-pipeline) adiciona uma sequência ao hash para distinguir linhas. Ambas as abordagens exigem uma decisão separada sobre o grão da fato.
- A [TLC](https://www.nyc.gov/site/tlc/businesses/e-hail-providers.page) descreve Flex Fare como tarifa antecipada. Preservar a modalidade separadamente do meio de pagamento é uma opção de modelagem.

Recomendação provisória para esses pares: manter as duas evidências na staging e simular uma viagem com os atributos do registro que informa passageiros e um indicador de Flex Fare. Isolar pares fora do padrão e preservar divergências financeiras para auditoria. Nenhuma deduplicação ou correção monetária foi aplicada.

## 03C — Sensibilidade da chave de negócio

Execute a [consulta 03C](../../transform/analyses/03c_business_key_sensitivity.sql) em `transform/`.

```sh
uv run --env-file ../.env dbt show --select 03c_business_key_sensitivity --limit -1
```

A consulta agrupa a staging inteira (37.945.493 linhas) e repete o agrupamento após os filtros da 03 (35.616.127 linhas). Cada estratégia acrescenta atributos à anterior. A coluna de excedentes soma o tamanho de cada grupo menos um. Grupos maiores que dois ficam fora das comparações de pares. As estratégias sem repetições não produzem linhas.

| Chave | Atributos acrescentados | Excedentes na staging | Excedentes após filtros | Pares válidos | Grupos válidos com 3+ linhas |
| --- | --- | ---: | ---: | ---: | ---: |
| A | Fornecedor e embarque | 15.773.391 | 14.424.979 | 5.552.756 | 3.546.269 |
| B | Desembarque | 616.916 | 407.822 | 407.665 | 77 |
| C | Zonas de embarque e desembarque | 575.298 | 393.654 | 393.654 | 0 |
| D | Distância em milhas | 575.235 | 393.614 | 393.614 | 0 |
| E | Total cobrado, usando o `trip_id` atual | 88.587 | 84.397 | 84.397 | 0 |

Na staging, D encontra 171.874 pares com totais não nulos de sinais opostos e mesmo módulo, candidatos a estorno. Os filtros de validade excluem os valores negativos. Um valor oposto não comprova uma correção. Na população válida, a distância separa apenas 40 pares de C, enquanto o valor total separa 309.217 pares de D.

### Efeito da escolha financeira

D encontra 377.527 pares válidos Flex Fare e cartão. Em 84.265 o total coincide. Nos outros 293.262, a tarifa base coincide e o total diverge. Em apenas 47 pares a diferença de gorjeta coincide exatamente com a diferença de total. Os outros 15.955 pares com totais divergentes em D não são Flex Fare e cartão.

Considerando somente os 377.527 pares Flex Fare e cartão de D, somar o menor total de cada par resulta em US$ 9.345.181,34. Escolher sempre o maior dá US$ 11.020.462,51. Escolher sempre Flex Fare soma US$ 1.513.539,27 a mais que escolher sempre cartão. São cenários de seleção, sem estimativa de receita real ou comprovação de cobrança duplicada.

**Decisão em aberto.** Manter E para rastrear os registros atuais e usar D para sinalizar candidatos. A 03B cobre apenas pares com total igual. Investigar os componentes dos totais divergentes, o fornecedor e a origem antes de estender qualquer regra. Nenhuma linha foi descartada.

## 03D — Tarifa base ou total na chave?

Execute a [consulta 03D](../../transform/analyses/03d_fare_vs_total.sql) em `transform/`.

```sh
uv run --env-file ../.env dbt show --select 03d_fare_vs_total --limit -1
```

A consulta agrupa pelos campos padronizados da staging. D usa fornecedor, horários, zonas e distância. E inclui o total e reproduz a composição do identificador atual. F acrescenta a tarifa base a D. Uma chave única em D continua única em E e F, por isso basta investigar os grupos repetidos em D. Os filtros de validade precedem o reagrupamento.

| Estratégia | Excedentes na staging | Excedentes após filtros | Chaves distintas após filtros |
| --- | ---: | ---: | ---: |
| D | 575.235 | 393.614 | 35.222.513 |
| E | 88.587 | 84.397 | 35.531.730 |
| F | 409.053 | 393.614 | 35.222.513 |

Em `key_*`, `group_count` conta chaves repetidas e `excess_rows` conta linhas além da primeira. As demais seções contam pares. Os recortes se sobrepõem. A seção `valid_pairs_*` compara apenas grupos D de duas linhas, que representam todos os grupos D repetidos após os filtros nesta execução.

### Quais registros mudariam de grupo?

Todos os 393.614 pares válidos têm a mesma tarifa base. F preserva os 84.397 pares de E e reúne outros 309.217 pares com totais divergentes. Destes, 293.262 são Flex Fare e cartão, 15.953 têm dois registros Flex Fare, um tem dois cartões e um combina cartão e dinheiro. A igualdade das tarifas não resolve qual registro conservar.

### Flex Fare e cartão com totais divergentes

Os 293.262 pares pertencem ao fornecedor 1. Por mês de embarque, foram 43.979 em julho, 66.341 em agosto, 85.413 em setembro e 97.529 em outubro de 2026. O total Flex Fare foi maior em 251.501 pares (85,76%) e o cartão em 41.761. As diferenças mais comuns, US$ 2,41 e US$ 2,43, ocorreram 381 vezes cada. Nenhum ajuste fixo explica o conjunto.

| Componente | Pares divergentes | Soma Flex Fare (US$) | Soma cartão (US$) |
| --- | ---: | ---: | ---: |
| Tarifa base | 0 | 5.887.159,60 | 5.887.159,60 |
| Adicionais | 256.013 | 11,00 | 806.170,75 |
| Congestionamento | 256.013 | 0,00 | 640.032,50 |
| Gorjeta | 54.693 | 239.581,38 | 81,23 |
| Total | 293.262 | 8.712.714,65 | 7.199.175,38 |

Os demais componentes coincidem. Os zeros incluem preenchimentos da staging. Em `component_diff`, as somas abrangem todos os pares do recorte. O delta de US$ 1.513.539,27 representa a diferença entre escolhas hipotéticas, sem comprovar receita ou cobrança indevida.

### Validação da hipótese da 03B

O resíduo é o total menos a soma dos nove componentes. Na linha cartão, retirar da soma congestionamento, CBD e aeroporto reduz as divergências acima de um centavo de 256.013 para zero. Aeroporto vale zero nos dois lados deste recorte. Na linha Flex Fare, incluir o congestionamento do cartão e substituir a gorjeta pela do cartão reduz as divergências de 292.953 para 292.915. Essa hipótese não se generaliza ao Flex Fare com totais divergentes. A consistência aritmética do cartão não determina o valor efetivamente pago.

**Recomendação.** Usar D para sinalizar candidatos após os filtros e a igualdade da tarifa como verificação adicional. F distingue grupos na staging bruta, mas não separou nenhum par válido de D neste período. Preservar os registros de origem e a chave atual até definir o tratamento de valores conflitantes. Separar os pares Flex Fare com cartão dos 15.955 demais pares divergentes. A consulta não escolhe vencedores.

## 04 — Qualidade temporal

Execute a [consulta 04](../../transform/analyses/04_trip_temporal_quality.sql) em `transform/`.

```sh
uv run --env-file ../.env dbt show --select 04_trip_temporal_quality --limit -1
```

A RAW contém o arquivo de origem. A consulta reproduz as conversões da staging e mede a duração em microssegundos para respeitar os limites inclusivos de 1 e 180 minutos. Leia separadamente `overall` (base inteira), `file` (mês do Parquet) e `outside` (embarques em outro mês, por origem e destino temporal).

| Duração | Registros |
| --- | ---: |
| Horário ausente | 0 |
| Negativa | 10 |
| Zero | 473.683 |
| Positiva abaixo de 1 minuto | 384.360 |
| De 1 a 180 minutos | 37.075.549 |
| Acima de 180 minutos | 11.891 |
| Total | 37.945.493 |

O filtro de duração isolado elimina 869.944 linhas (2,29%). Entre as durações válidas, 424.314 atravessam a meia-noite, incluindo 16.683 viradas de mês. O intervalo completo vai de −300.517,52 a 17.165,42 minutos. Antes da limpeza, os percentis P01, P25, P50, P75, P95 e P99 são 0, 8,53, 14,27, 22,60, 43,88 e 70,40 minutos.

Dos 203 embarques fora do mês do próprio arquivo, 49 estão fora de todo o período de janeiro a outubro de 2026. Os filtros da 03C preservam 35.616.127 linhas antes da deduplicação, incluindo 178 fora do mês de origem. Entre elas, oito têm embarques em 2008 ou 2009. O primeiro embarque restante ocorre em 30/12/2008 às 23h06 e o último desembarque em 06/11/2026 às 22h59min09s.

A análise 04B define o tratamento dos oito casos históricos. Distinguir uma data distante do período de carga de uma viagem que apenas cruza a meia-noite. Nenhum novo filtro foi aplicado.

## 04B — Tolerância para o mês de embarque

Execute a [consulta 04B](../../transform/analyses/04b_pickup_tolerance.sql) em `transform/`. Cada linha descreve um embarque fora do mês de origem. As colunas `keep_*m` simulam janelas em minutos. A coluna `passes_filters` indica aprovação nos filtros anteriores à deduplicação.

```sh
uv run --env-file ../.env dbt show --select 04b_pickup_tolerance --limit -1
```

Dos 203 casos, 25 já caem nos filtros atuais. Para os outros 178, a janela considera a distância ao início do mês se o embarque é anterior, ou ao início do mês seguinte se é posterior. O limite inferior é inclusivo e o superior é exclusivo.

| Tolerância em cada extremidade | Mantidos dos 203 | Mantidos dos 178 | Exclusões adicionais | Soma dos totais excluídos (US$) |
| --- | ---: | ---: | ---: | ---: |
| Sem tolerância | 0 | 0 | 178 | 5.618,24 |
| 30 minutos | 88 | 83 | 95 | 2.978,85 |
| 3 horas | 94 | 87 | 91 | 2.899,78 |
| 24 horas | 117 | 108 | 70 | 2.262,22 |
| 48 horas | 140 | 127 | 51 | 1.765,23 |
| 72 horas | 154 | 139 | 39 | 1.396,14 |
| 7 dias | 175 | 159 | 19 | 813,59 |

As 58 viagens que começam antes do mês e desembarcam dentro dele seriam preservadas com 30 minutos. Entre os 178 casos, 159 ficam a até 6 dias, 7 horas, 40 minutos e 40 segundos da borda. O próximo afastamento supera 41 dias. Há 11 embarques de abril no arquivo de junho (US$ 442,12) e oito de 2008 ou 2009 (US$ 371,47). Todos os 19 são do fornecedor 2.

**Decisão aprovada.** Usar sete dias de tolerância em cada extremidade como critério de coerência com o arquivo. Essa janela preserva o grupo próximo das bordas e sinaliza os dois grupos distantes. Proximidade não comprova que uma data esteja correta. Reavaliar a distribuição nas próximas cargas. Filtrar pelo período analítico separadamente, pois a tolerância aceita embarques em dezembro de 2025 e novembro de 2026.

```sql
pickup_at >= dateadd(day, -{{ var('trip_date_tolerance_days') }}, source_month)
and pickup_at < dateadd(day, {{ var('trip_date_tolerance_days') }}, dateadd(month, 1, source_month))
```

A staging preserva todas as linhas e expõe `source_month` como o primeiro dia do mês do arquivo. O teste `not_null` detecta falhas de extração. A coluna `within_tolerance` da análise 04B simula a regra da futura intermediate usando `trip_date_tolerance_days` do `dbt_project.yml`. A janela permite viradas de ano. O ano analítico segue `pickup_at`.

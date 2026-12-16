# Qualidade dos dados de Yellow Taxi

Resultados de 16/12/2026 para dez arquivos de janeiro a outubro de 2026. As consultas leem a base atual e podem produzir resultados diferentes após novas cargas.

## Reprodução

Na pasta `transform/`, com as views e seeds carregadas, execute cada consulta separadamente.

```sh
uv run --env-file ../.env dbt show --select 01_trip_overview --limit -1
uv run --env-file ../.env dbt show --select 02_trip_completeness --limit -1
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

Na futura intermediate, manter contagens positivas em qualquer modalidade e aceitar nulos apenas para Flex Fare, sempre sujeitos aos outros filtros. Excluir zeros e negativos. Preservar o nulo e informar a cobertura dos indicadores de passageiros. Recalcular na análise 03 quantos pares sobrevivem antes de definir o desempate.

Para testar após cada carga, execute em `transform/`.

```sh
uv run --env-file ../.env dbt test --select assert_passenger_count_missing_only_for_flex_fare
```

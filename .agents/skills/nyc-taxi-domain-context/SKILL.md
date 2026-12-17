---
name: nyc-taxi-domain-context
description: Define regras de negócio, dicionário oficial de códigos (TLC), critérios de saneamento de anomalias, granularidade e fórmulas de métricas para o dataset NYC Yellow Taxi.
---

# NYC Taxi Domain Context

Contexto oficial de negócio para modelagem dos dados públicos de corridas de táxi amarelo de Nova York (NYC TLC Trip Record Data).

---

## 1. Dicionários de Dados

### Dicionário da Fonte Bruta (`yellow_tripdata-<year>_<month>.parquet`)

| Coluna                  | Descrição                                                               |
| :---------------------- | :---------------------------------------------------------------------- |
| `VendorID`              | Código do fornecedor do sistema de taxímetro.                           |
| `tpep_pickup_datetime`  | Data e hora em que o taxímetro foi acionado.                            |
| `tpep_dropoff_datetime` | Data e hora em que o taxímetro foi desligado.                           |
| `passenger_count`       | Número de passageiros informado pelo motorista.                         |
| `trip_distance`         | Distância percorrida em milhas registrada pelo taxímetro.               |
| `RatecodeID`            | Código da tarifa final aplicada ao término da corrida.                  |
| `store_and_fwd_flag`    | Indica se o registro ficou retido na memória do veículo antes do envio. |
| `PULocationID`          | ID da zona TLC onde o passageiro embarcou.                              |
| `DOLocationID`          | ID da zona TLC onde o passageiro desembarcou.                           |
| `payment_type`          | Código do método de pagamento utilizado pelo passageiro.                |
| `fare_amount`           | Tarifa base calculada pelo tempo e distância no taxímetro.              |
| `extra`                 | Sobretaxas diversas (horário de pico e adicional noturno).              |
| `mta_tax`               | Imposto fixo da autoridade metropolitana de transporte (MTA).           |
| `tip_amount`            | Valor da gorjeta (registrado apenas em cartão).                         |
| `tolls_amount`          | Valor total de pedágios pagos durante o trajeto.                        |
| `improvement_surcharge` | Taxa de melhoria cobrada na bandeirada.                                 |
| `total_amount`          | Valor total cobrado do passageiro (não inclui gorjetas em dinheiro).    |
| `congestion_surcharge`  | Taxa de congestionamento para corridas em Manhattan.                    |
| `airport_fee`           | Taxa adicional para embarques nos aeroportos LaGuardia e JFK.           |
| `cbd_congestion_fee`    | Taxa por corrida cobrada na Zona de Alívio de Congestionamento da MTA.  |

---

### Dicionário da Fonte Externa (`zones.csv`)

| Coluna         | Descrição                                                                                 |
| :------------- | :---------------------------------------------------------------------------------------- |
| `LocationID`   | Código identificador único da zona geográfica definida pela TLC (valores de `1` a `265`). |
| `Borough`      | Distrito administrativo (bairro principal) de Nova York onde a zona está localizada.      |
| `Zone`         | Nome específico do bairro, área comercial ou ponto de referência.                         |
| `service_zone` | Categoria de operação tarifária da zona                                                   |

### Dicionário de Mapeamento Técnico da Fonte Bruta (`yellow_tripdata-<year>_<month>.parquet`)

| Coluna Bruta (Origem)   | Tipo Origem (Raw) | Coluna Padronizada (dbt)       | Tipo Destino (Staging) |
| :---------------------- | :---------------- | :----------------------------- | :--------------------- |
| `VendorID`              | `INT`             | `vendor_id`                    | `VARCHAR`              |
| `RatecodeID`            | `INT`             | `rate_code_id`                 | `VARCHAR`              |
| `PULocationID`          | `INT`             | `pickup_location_id`           | `VARCHAR`              |
| `DOLocationID`          | `INT`             | `dropoff_location_id`          | `VARCHAR`              |
| `payment_type`          | `INT`             | `payment_type_id`              | `VARCHAR`              |
| `store_and_fwd_flag`    | `STRING`          | `store_and_fwd_flag`           | `VARCHAR`              |
| `passenger_count`       | `INT`             | `passenger_count`              | `INTEGER`              |
| `trip_distance`         | `FLOAT`           | `trip_distance_miles`          | `NUMERIC(18, 2)`       |
| `fare_amount`           | `FLOAT`           | `fare_amount`                  | `NUMERIC(18, 2)`       |
| `extra`                 | `FLOAT`           | `extra_amount`                 | `NUMERIC(18, 2)`       |
| `mta_tax`               | `FLOAT`           | `mta_tax_amount`               | `NUMERIC(18, 2)`       |
| `tip_amount`            | `FLOAT`           | `tip_amount`                   | `NUMERIC(18, 2)`       |
| `tolls_amount`          | `FLOAT`           | `tolls_amount`                 | `NUMERIC(18, 2)`       |
| `improvement_surcharge` | `FLOAT`           | `improvement_surcharge_amount` | `NUMERIC(18, 2)`       |
| `congestion_surcharge`  | `FLOAT`           | `congestion_surcharge_amount`  | `NUMERIC(18, 2)` anulável |
| `airport_fee`           | `FLOAT`           | `airport_fee_amount`           | `NUMERIC(18, 2)`       |
| `cbd_congestion_fee`    | `FLOAT`           | `cbd_congestion_fee_amount`    | `NUMERIC(18, 2)`       |
| `total_amount`          | `FLOAT`           | `total_amount`                 | `NUMERIC(18, 2)`       |
| `tpep_pickup_datetime`  | `VARIANT`         | `pickup_at`                    | `TIMESTAMP_NTZ`        |
| `tpep_dropoff_datetime` | `VARIANT`         | `dropoff_at`                   | `TIMESTAMP_NTZ`        |
| `source_filename`       | `VARCHAR`         | `source_month`                 | `DATE`                 |

### Dicionário de Mapeamento Técnico da Fonte Externa (`zones.csv`)

| Coluna Bruta (Origem) | Tipo Origem (CSV/Seed) | Coluna Padronizada (dbt) | Tipo Destino (Staging) |
| :-------------------- | :--------------------- | :----------------------- | :--------------------- |
| `LocationID`          | `INT`                  | `location_id`            | `VARCHAR`              |
| `Borough`             | `STRING`               | `borough`                | `VARCHAR`              |
| `Zone`                | `STRING`               | `zone`                   | `VARCHAR`              |
| `service_zone`        | `STRING`               | `service_zone`           | `VARCHAR`              |

### Dicionário de Códigos e Domínios (`Lookup Tables`)

Tradução oficial dos códigos numéricos da origem para criação de `seeds/` e validação via `accepted_values`. Na tabela `vendors`, foi incluída artificialmente a linha `-1` (`Null/Unknown`), que não vem dos dados naturais da origem e serve como tratamento de valores nulos na camada `staging`:

#### `seeds/vendors.csv`

| `vendor_id` | `vendor_name`                     |
| :---------- | :-------------------------------- |
| `1`         | Creative Mobile Technologies, LLC |
| `2`         | Curb Mobility, LLC                |
| `6`         | Myle Technologies Inc             |
| `7`         | Helix                             |
| `-1`        | Null/Unknown                      |

#### `seeds/rate_codes.csv`

| `rate_code_id` | `rate_code_description` |
| :------------- | :---------------------- |
| `1`            | Standard rate           |
| `2`            | JFK                     |
| `3`            | Newark                  |
| `4`            | Nassau or Westchester   |
| `5`            | Negotiated fare         |
| `6`            | Group ride              |
| `99`           | Null/Unknown            |

#### `seeds/payment_types.csv`

| `payment_type_id` | `payment_type_description` |
| :---------------- | :------------------------- |
| `0`               | Flex Fare trip             |
| `1`               | Credit card                |
| `2`               | Cash                       |
| `3`               | No charge                  |
| `4`               | Dispute                    |
| `5`               | Unknown                    |
| `6`               | Voided trip                |

#### `seeds/hours.csv`

| `hour_id` | `day_period` | `tariff_type` |
| :-------- | :----------- | :------------ |
| `00`      | Night        | Overnight     |
| `01`      | Night        | Overnight     |
| `02`      | Night        | Overnight     |
| `03`      | Night        | Overnight     |
| `04`      | Night        | Overnight     |
| `05`      | Night        | Overnight     |
| `06`      | Morning      | Standard      |
| `07`      | Morning      | Standard      |
| `08`      | Morning      | Standard      |
| `09`      | Morning      | Standard      |
| `10`      | Morning      | Standard      |
| `11`      | Morning      | Standard      |
| `12`      | Afternoon    | Standard      |
| `13`      | Afternoon    | Standard      |
| `14`      | Afternoon    | Standard      |
| `15`      | Afternoon    | Standard      |
| `16`      | Afternoon    | Rush Hour     |
| `17`      | Afternoon    | Rush Hour     |
| `18`      | Evening      | Rush Hour     |
| `19`      | Evening      | Rush Hour     |
| `20`      | Evening      | Overnight     |
| `21`      | Evening      | Overnight     |
| `22`      | Night        | Overnight     |
| `23`      | Night        | Overnight     |

#### `seeds/zones.csv` (**Tabela Externa**)

- **Origem:** Arquivo oficial externo da TLC contendo as colunas `LocationID`, `Borough`, `Zone` e `service_zone` (não deve ser criado manualmente do zero, apenas importado).
- **Códigos Especiais Nativos:** Na coluna `LocationID`, o código `264` representa `Unknown` e o código `265` representa `Outside of NYC`.

---

## 2. Regras de Limpeza e Saneamento

### Camada `Staging`

#### `stg_nyc_taxi__yellow_trips.sql`

- Ler os dados brutos da fonte `{{ source('nyc_taxi', 'yellow_tripdata') }}`.
- Renomear e tipar as colunas de acordo com a seção `Dicionário de Mapeamento Técnico da Fonte Bruta (yellow_tripdata-<year>_<month>.parquet)`.
- Extrair `source_month` do sufixo `YYYY-MM.parquet` de `source_filename` como o primeiro dia do mês. Exigir `not_null`, preservar todas as linhas na staging e manter esse metadado fora de `trip_id`.
- Valores nulos na coluna `vendor_id` devem ser mapeados como `-1` (`Null/Unknown`).
- Valores nulos na coluna `rate_code_id` devem ser mapeados como `99` (`Null/Unknown`).
- Valores nulos na coluna `payment_type_id` devem ser mapeados como `5` (`Unknown`).
- Valores nulos na coluna `store_and_fwd_flag` devem ser mapeados como `u` (`Unknown`).
- Valores nulos nas colunas de taxas, pedágios e adicionais (`extra_amount`, `mta_tax_amount`, `tip_amount`, `tolls_amount`, `improvement_surcharge_amount`, `airport_fee_amount` e `cbd_congestion_fee_amount`) devem ser mapeados como `0`.
- Valores nulos nas colunas `fare_amount` e `total_amount` devem ser mantidos como `null`.
- Preservar nulos e zeros originais de `congestion_surcharge_amount` (NYS). O teste `assert_nys_missing_only_for_flex_fare` falha para NYS nula fora de Flex Fare, inclusive quando o pagamento é nulo. Aceitar NYS informada em Flex Fare. Manter o tratamento de CBD separado.
- Preservar `passenger_count` como recebido, sem imputação. O teste singular `assert_passenger_count_missing_only_for_flex_fare` deve falhar se a contagem estiver nula e `payment_type_id` for diferente de `'0'` ou nulo. Flex Fare aceita contagem informada.
- Preservar a distância tipada, inclusive zeros e extremos, na staging e na geração de `trip_id`.
- Gerar chave substituta (`trip_id`) via `dbt_utils.generate_surrogate_key` **após** a tipagem (`CAST`) e o tratamento de nulos (`COALESCE`), combinando `vendor_id`, `pickup_at`, `dropoff_at`, `pickup_location_id`, `dropoff_location_id`, `trip_distance_miles` e `total_amount`.

#### `stg_nyc_taxi__zones.sql`

- Ler os dados estáticos da seed `{{ ref('zones') }}`.
- Renomear e tipar as colunas de acordo com a seção `Dicionário de Mapeamento Técnico da Fonte Externa (zones.csv)`.
- Aplicar `lower()` e `trim()` em todas as colunas textuais da tabela.
- Valores nulos ou strings `'n/a'` na coluna `service_zone` (presentes nos códigos `264` e `265`) devem ser padronizados como `'unknown'`.

### Unicidade das corridas

Aplicar `not_null` com severidade `error` ao `trip_id` nas três camadas. Em `stg_nyc_taxi__yellow_trips`, manter todas as linhas e configurar `unique` com severidade `warn`. Em `int_trips_validated` e `fct_trips`, exigir `unique` com severidade `error`.

### Camada `Intermediate`

#### `int_trips_validated.sql`

- Ler os dados de `{{ ref('stg_nyc_taxi__yellow_trips') }}`.

**1. Aplicar os filtros de validade antes de deduplicar.** Assim, uma linha inválida não pode ocupar o lugar de outra válida com o mesmo identificador.

- Validar o embarque pelo mês do arquivo. Usar `var('trip_date_tolerance_days')` do dbt (padrão de 7 dias corridos) em ambas as extremidades. Incluir o instante inicial de `source_month` menos a tolerância e excluir o instante inicial do mês seguinte mais a tolerância. Permitir viradas de ano sem exigir igualdade de anos. O calendário analítico de embarque segue `pickup_at`.
- Registros onde `dropoff_at <= pickup_at` devem ser removidos.
- Registros com corridas de duração menor que **1 minuto** ou maior que **3 horas / 180 minutos** devem ser removidos.
- **Distância e velocidade (opção B das análises 05 e 06).** Aplicar a [regra unificada](../../../docs/data-quality/trip-data-profiling.md#decisões-de-negócio) a todos os fornecedores e pagamentos elegíveis. Após validar a duração, usar `duration_us = datediff(microsecond, pickup_at, dropoff_at)`. Comparar antes de arredondar ou substituir a distância.
  - Excluir distâncias negativas. Manter distâncias positivas com velocidade até 100 mph, inclusive, sem teto de milhas.
  - Para distância zero ou velocidade superior a 100 mph (`trip_distance_miles * 3600000000 > 100 * duration_us`), manter somente se ambas as zonas estiverem identificadas no cadastro TLC, forem distintas e nenhuma for nula, `264` ou `265`. Excluir os demais casos desse grupo.
  - Nas exceções mantidas, definir `trip_distance_miles` e `avg_speed_mph` como `NULL`. Preservar horários, duração, valores e `trip_id` da staging. Não imputar milhas nem recalcular a chave.
- **Passageiros (opção C da [07](../../../docs/data-quality/trip-data-profiling.md#decisões-de-negócio)).** Validar a contagem original antes de saneá-la. Excluir negativos. Aceitar nulos de origem apenas em Flex Fare (`payment_type_id = '0'`). A ausência fora de Flex Fare continua sendo falha na staging.
- Preservar valores de 1 a 6. Para zero ou acima de 6, manter a corrida e converter somente `passenger_count` em `NULL`, em qualquer modalidade. Não imputar passageiros nem exigir zonas distintas por causa da ocupação. Aplicar os demais filtros, inclusive a opção B de distância e velocidade, de forma independente.
- Registros com disputas ou erros de taxímetro onde `fare_amount IS NULL`, `fare_amount <= 0`, `total_amount IS NULL` ou `total_amount <= 0` devem ser removidos.
- Registros com `payment_type_id IN ('3', '4', '6')` (`No charge`, `Dispute`, `Voided trip`) devem ser removidos.

**2. Deduplicar após os filtros, usando os valores originais da staging para comparar as viagens.**

- Classificar os grupos sobre a mesma população elegível antes de retirar linhas. Preservar o `trip_id` de sete campos e o registro escolhido inteiro. Não criar outra chave nem combinar valores de ocorrências diferentes.
- **1B.** Em pares de mesmo `trip_id` com exatamente uma linha Flex Fare, manter a outra. Isso preserva o total e amplia a cobertura de ocupação e taxas. Sinalizar chaves repetidas fora desse padrão e bloquear a publicação se a unicidade falhar.
- **3C.** Agrupar por fornecedor, horários, zonas e distância original. Somente se houver exatamente duas linhas, mesma tarifa base, totais distintos e pagamentos Flex Fare e cartão, manter o cartão. Preservar os demais IDs distintos e sinalizar os pares não resolvidos para revisão. A prioridade é analítica e não confirma a cobrança efetiva.

**3. Calcular chaves e métricas sobre as corridas válidas, com uma linha por `trip_id`.**

- Deve ser criada a chave `pickup_date_key` referenciando `dim_dates.date_key`.
- Deve ser criada a chave `dropoff_date_key` referenciando `dim_dates.date_key`.
- Deve ser criada a chave `pickup_hour_id` referenciando `dim_hours.hour_id`.
- Deve ser criada a chave `dropoff_hour_id` referenciando `dim_hours.hour_id`.
- Calcular `trip_duration_minutes = duration_us / 60000000` e `avg_speed_mph = trip_distance_miles * 3600000000 / duration_us` com a distância saneada. Arredondar apenas na saída.
- **2.1D.** Manter `tip_amount` e `tip_percentage = 100 * tip_amount / fare_amount` sem teto. Apresentar mediana e percentual ponderado (`100 * sum(tip_amount) / nullif(sum(fare_amount), 0)`) por pagamento.
- **2.2C.** Publicar `estimated_driver_gross_revenue = fare_amount + tip_amount` se a soma não superar `total_amount + 0.01`. Caso contrário, anular apenas a receita estimada. Usar os componentes originais na conciliação das taxas.
- **Taxas e pedágios — A+ e estratégia 4 da [08](../../../docs/data-quality/trip-data-profiling.md#decisões-de-negócio).** Usar as [macros financeiras](../../../transform/macros/fees_and_tolls.sql) após a deduplicação.
  1. Calcular `fees_and_tolls_a_plus()` com os sete componentes extra, MTA, pedágios, melhoria, NYS, aeroporto e CBD. Usar zero para NYS ausente apenas na soma. Para fornecedor 1 em cartão ou dinheiro, omitir NYS e CBD da soma separada quando extra cobre ambas. Omitir também a taxa positiva de aeroporto se extra cobrir as três. Monitorar o padrão de US$ 0,75 sem regra adicional.
  2. Aplicar `reconciled_fees_and_tolls('fees_plus')` em todas as modalidades. Publicar somente se o candidato for não negativo, pelo menos igual aos pedágios e `abs(total_amount - fare_amount - tip_amount - fees_plus) <= 0.01`. Caso contrário, definir apenas `total_fees_and_tolls` como `NULL`. Preservar a corrida e os valores registrados. O resíduo serve apenas à auditoria.

---

## 3. Modelo Dimensional (`marts`)

Manter as sete tabelas públicas com contratos obrigatórios diretamente em `transform/models/marts/`, sem subpasta de domínio nem clustering explícito. Recriar as dimensões com chaves naturais e atributos atuais (SCD tipo 1). A fato preserva o `trip_id` calculado e exclui `source_month` e `tolls_amount`, usados na auditoria da intermediate.

No Streamlit planejado, usar aliases para consultar a mesma dimensão de zonas, datas ou horas nos papéis de embarque e desembarque. Calcular as quatro coberturas no recorte selecionado. A classificação horária é indicativa e não comprova cobrança.

### Visão Geral do Star Schema (`marts`)

| Tabela              | Tipo     | Grão                          | Chave Primária    | Origem Principal       |
| :------------------ | :------- | :---------------------------- | :---------------- | :--------------------- |
| `fct_trips`         | Fato     | 1 linha por corrida válida    | `trip_id`         | `int_trips_validated`  |
| `dim_dates`         | Dimensão | 1 linha por dia calendário    | `date_key`        | `int_trips_validated`  |
| `dim_zones`         | Dimensão | 1 linha por zona TLC          | `location_id`     | `stg_nyc_taxi__zones`  |
| `dim_vendors`       | Dimensão | 1 linha por fornecedor        | `vendor_id`       | `ref('vendors')`       |
| `dim_rate_codes`    | Dimensão | 1 linha por código de tarifa  | `rate_code_id`    | `ref('rate_codes')`    |
| `dim_payment_types` | Dimensão | 1 linha por tipo de pagamento | `payment_type_id` | `ref('payment_types')` |
| `dim_hours`         | Dimensão | 1 linha por hora do dia       | `hour_id`         | `ref('hours')`         |

---

### Contrato de Colunas por Tabela

#### `fct_trips`

| Coluna                  | Tipo Snowflake   | Papel / Regra                  | Descrição                                                |
| :---------------------- | :--------------- | :----------------------------- | :------------------------------------------------------- |
| `trip_id`               | `VARCHAR`        | PK (`unique`, `not_null`)      | Identificador único da corrida.                          |
| `vendor_id`             | `VARCHAR`        | FK -> `dim_vendors`            | Código do fornecedor do taxímetro.                       |
| `rate_code_id`          | `VARCHAR`        | FK -> `dim_rate_codes`         | Código da tarifa aplicada.                               |
| `payment_type_id`       | `VARCHAR`        | FK -> `dim_payment_types`      | Código do método de pagamento.                           |
| `pickup_location_id`    | `VARCHAR`        | FK -> `dim_zones`              | Zona TLC de embarque.                                    |
| `dropoff_location_id`   | `VARCHAR`        | FK -> `dim_zones`              | Zona TLC de desembarque.                                 |
| `pickup_date_key`       | `VARCHAR`        | FK -> `dim_dates`              | Data do embarque para análise calendária.                |
| `dropoff_date_key`      | `VARCHAR`        | FK -> `dim_dates`              | Data do desembarque para análise calendária.             |
| `pickup_hour_id`        | `VARCHAR`        | FK -> `dim_hours`              | Hora do embarque para análise de período/tarifa.         |
| `dropoff_hour_id`       | `VARCHAR`        | FK -> `dim_hours`              | Hora do desembarque para análise de período/tarifa.      |
| `pickup_at`             | `TIMESTAMP_NTZ`  | Atributo temporal (`not_null`) | Data e hora do embarque.                                 |
| `dropoff_at`            | `TIMESTAMP_NTZ`  | Atributo temporal (`not_null`) | Data e hora do desembarque.                              |
| `passenger_count`       | `INTEGER`        | Métrica anulável               | De 1 a 6 ou NULL se a ocupação for desconhecida. |
| `trip_distance_miles`   | `NUMERIC(18, 2)` | Métrica anulável | Milhas positivas ou NULL nas exceções da opção B. |
| `trip_duration_minutes` | `NUMERIC(18, 2)` | Métrica calculada (`not_null`) | De 1 a 180 minutos, inclusive nas exceções. |
| `avg_speed_mph`         | `NUMERIC(18, 2)` | Métrica calculada anulável | Até 100 mph, nula se e somente se a distância for nula. |
| `fare_amount`           | `NUMERIC(18, 2)` | Métrica financeira             | Valor da tarifa base.                                    |
| `tip_amount`            | `NUMERIC(18, 2)` | Métrica financeira             | Valor da gorjeta.                                        |
| `tip_percentage`        | `NUMERIC(18, 2)` | Métrica calculada              | Percentual da gorjeta sobre a tarifa base.               |
| `total_fees_and_tolls`  | `NUMERIC(18, 2)` | Métrica calculada anulável     | A+ conciliada pela estratégia 4 ou NULL. |
| `estimated_driver_gross_revenue` | `NUMERIC(18, 2)` | Métrica anulável | Estimativa de tarifa mais gorjeta, sujeita à regra 2.2C. |
| `total_amount`          | `NUMERIC(18, 2)` | Métrica financeira             | Valor total cobrado do passageiro.                       |

#### Contrato das métricas de viagem

Em `int_trips_validated` e `fct_trips`, validar a nulidade conjunta de distância e velocidade. Exigir zonas distintas e identificadas quando ambas forem nulas. Uma velocidade positiva muito baixa pode arredondar para 0,00 mph.

Em `int_trips_validated` e `fct_trips`, aceitar `passenger_count IS NULL OR passenger_count BETWEEN 1 AND 6`. Não reaplicar o teste de nulos da staging após o saneamento. Validar a cobertura e as métricas com uma linha por `trip_id`.

Incluir corridas com ocupação ou distância desconhecida em volume, valores e duração. Para velocidade, distância e receita por milha, considerar somente distâncias positivas em ambos os termos de cada razão. Para média e soma de passageiros informados, usar apenas contagens conhecidas, sem substituir nulos por zero. Uma métrica que depende dos dois atributos requer ambos disponíveis.

Em `int_trips_validated`, conferir o piso dos pedágios antes de projetar a fato. Em ambas as camadas, testar que taxas publicadas são não negativas e conciliam até um centavo. Manter zeros válidos, excluir nulos das somas e médias de taxas e publicar a cobertura por fornecedor e pagamento. Sem taxas conciliadas, a soma é nula.

Calcular as coberturas como indicadores agregados sobre todas as corridas válidas e deduplicadas do recorte, antes dos filtros específicos das métricas. Não armazenar percentuais por corrida nem fazer média de percentuais entre grupos.

| Indicador | Fórmula |
| --- | --- |
| `passenger_coverage_pct` | `100.0 * count(passenger_count) / nullif(count(*), 0)` |
| `driver_revenue_coverage_pct` | `100.0 * count(estimated_driver_gross_revenue) / nullif(count(*), 0)` |
| `fees_coverage_pct` | `100.0 * count(total_fees_and_tolls) / nullif(count(*), 0)` |
| `distance_coverage_pct` | `100.0 * count(trip_distance_miles) / nullif(count(*), 0)` |

Se o recorte estiver vazio, retornar `NULL`. Se houver corridas, mas nenhuma contagem válida, a cobertura de passageiros é 0% e a média de ocupação é `NULL`.

### Contratos das Dimensões (`marts`)

#### `dim_dates`

| Coluna         | Tipo Snowflake | Papel / Regra                   | Descrição                                                                        |
| :------------- | :------------- | :------------------------------ | :------------------------------------------------------------------------------- |
| `date_key`     | `VARCHAR`      | PK (`unique`, `not_null`)       | YYYYMMDD de janeiro a dezembro dos anos completos entre o primeiro embarque e o último desembarque válidos. |
| `full_date`    | `DATE`         | Atributo (`unique`, `not_null`) | Data calendário completa.                                                        |
| `year`         | `INTEGER`      | Atributo (`not_null`)           | Ano calendário.                                                                  |
| `quarter`      | `INTEGER`      | Atributo (`not_null`)           | Trimestre do ano.                                                                |
| `month`        | `INTEGER`      | Atributo (`not_null`)           | Mês numérico.                                                                    |
| `month_name`   | `VARCHAR`      | Atributo (`not_null`)           | Nome do mês.                                                                     |
| `day`          | `INTEGER`      | Atributo (`not_null`)           | Dia do mês.                                                                      |
| `weekday`      | `INTEGER`      | Atributo (`not_null`)           | Dia ISO de 1 (segunda) a 7 (domingo).                                                         |
| `weekday_name` | `VARCHAR`      | Atributo (`not_null`)           | Nome do dia da semana.                                                           |
| `is_weekend`   | `BOOLEAN`      | Atributo (`not_null`)           | Indica se o dia corresponde a fim de semana.                                     |

---

#### `dim_zones`

| Coluna         | Tipo Snowflake | Papel / Regra             | Descrição                                                           |
| :------------- | :------------- | :------------------------ | :------------------------------------------------------------------ |
| `location_id`  | `VARCHAR`      | PK (`unique`, `not_null`) | Identificador da zona TLC.                                          |
| `borough`      | `VARCHAR`      | Atributo (`not_null`)     | Distrito administrativo de Nova York padronizado.                   |
| `zone`         | `VARCHAR`      | Atributo (`not_null`)     | Nome específico da zona, bairro ou ponto de referência padronizado. |
| `service_zone` | `VARCHAR`      | Atributo (`not_null`)     | Categoria de operação tarifária da zona.                            |

---

#### `dim_vendors`

| Coluna        | Tipo Snowflake | Papel / Regra                   | Descrição                                             |
| :------------ | :------------- | :------------------------------ | :---------------------------------------------------- |
| `vendor_id`   | `VARCHAR`      | PK (`unique`, `not_null`)       | Código do fornecedor do sistema de taxímetro.         |
| `vendor_name` | `VARCHAR`      | Atributo (`unique`, `not_null`) | Nome oficial do fornecedor ou rótulo de desconhecido. |

---

#### `dim_rate_codes`

| Coluna                  | Tipo Snowflake | Papel / Regra                   | Descrição                                              |
| :---------------------- | :------------- | :------------------------------ | :----------------------------------------------------- |
| `rate_code_id`          | `VARCHAR`      | PK (`unique`, `not_null`)       | Código da tarifa final aplicada ao término da corrida. |
| `rate_code_description` | `VARCHAR`      | Atributo (`unique`, `not_null`) | Descrição oficial do código de tarifa TLC.             |

---

#### `dim_payment_types`

| Coluna                     | Tipo Snowflake | Papel / Regra             | Descrição                                           |
| :------------------------- | :------------- | :------------------------ | :-------------------------------------------------- |
| `payment_type_id`          | `VARCHAR`      | PK (`unique`, `not_null`) | Código do método de pagamento utilizado na corrida. |
| `payment_type_description` | `VARCHAR`      | Atributo (`not_null`)     | Descrição oficial do método de pagamento TLC.       |

---

#### `dim_hours`

| Coluna        | Tipo Snowflake | Papel / Regra             | Descrição                                 |
| :------------ | :------------- | :------------------------ | :---------------------------------------- |
| `hour_id`     | `VARCHAR`      | PK (`unique`, `not_null`) | Hora do dia no formato de dois dígitos.   |
| `day_period`  | `VARCHAR`      | Atributo (`not_null`)     | Período do dia.                           |
| `tariff_type` | `VARCHAR`      | Atributo (`not_null`)     | Classificação tarifária por faixa horária |

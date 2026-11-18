---
name: nyc-taxi-domain-context
description: Define regras de negóciom dicionário oficial de códigos (TLC), critérios de saneamento de anomalias, granularidade e fórmulas de métricas para o dataset NYC Yellow Taxi.
---

# NYC Taxi Domain Context

Contexto oficial de negócio para modelagem dos dados públicos de corridas de táxi amarelo de Nova York (NYC TLC Trip Record Data).

---

## 1. Dicionários de Dados

### Dicionário da Fonte Bruta (`yellow_tripdata-<year>_<month>.parquet`)

| Coluna | Descrição |
| :--- | :--- |
| `VendorID` | Código do fornecedor do sistema de taxímetro. |
| `tpep_pickup_datetime` | Data e hora em que o taxímetro foi acionado. |
| `tpep_dropoff_datetime` | Data e hora em que o taxímetro foi desligado. |
| `passenger_count` | Número de passageiros informado pelo motorista. |
| `trip_distance` | Distância percorrida em milhas registrada pelo taxímetro. |
| `RatecodeID` | Código da tarifa final aplicada ao término da corrida. |
| `store_and_fwd_flag` | Indica se o registro ficou retido na memória do veículo antes do envio. |
| `PULocationID` | ID da zona TLC onde o passageiro embarcou. |
| `DOLocationID` | ID da zona TLC onde o passageiro desembarcou. |
| `payment_type` | Código do método de pagamento utilizado pelo passageiro. |
| `fare_amount` | Tarifa base calculada pelo tempo e distância no taxímetro. |
| `extra` | Sobretaxas diversas (horário de pico e adicional noturno). |
| `mta_tax` | Imposto fixo da autoridade metropolitana de transporte (MTA). |
| `tip_amount` | Valor da gorjeta (registrado apenas em cartão). |
| `tolls_amount` | Valor total de pedágios pagos durante o trajeto. |
| `improvement_surcharge` | Taxa de melhoria cobrada na bandeirada. |
| `total_amount` | Valor total cobrado do passageiro (não inclui gorjetas em dinheiro). |
| `congestion_surcharge` | Taxa de congestionamento para corridas em Manhattan. |
| `airport_fee` | Taxa adicional para embarques nos aeroportos LaGuardia e JFK. |
| `cbd_congestion_fee` | Taxa por corrida cobrada na Zona de Alívio de Congestionamento da MTA. |
---

### Dicionário da Fonte Externa (`zones.csv`)

| Coluna | Descrição |
| :--- | :--- |
| `LocationID` | Código identificador único da zona geográfica definida pela TLC (valores de `1` a `265`). |
| `Borough` | Distrito administrativo (bairro principal) de Nova York onde a zona está localizada. |
| `Zone` | Nome específico do bairro, área comercial ou ponto de referência. |
| `service_zone` | Categoria de operação tarifária da zona|

### Dicionário de Mapeamento Técnico da Fonte Bruta (`yellow_tripdata-<year>_<month>.parquet`)

| Coluna Bruta (Origem) | Tipo Origem (Raw) | Coluna Padronizada (dbt) | Tipo Destino (Staging) |
| :--- | :--- | :--- | :--- |
| `VendorID` | `INT` | `vendor_id` | `VARCHAR` |
| `RatecodeID` | `INT` | `rate_code_id` | `VARCHAR` |
| `PULocationID` | `INT` | `pickup_location_id` | `VARCHAR` |
| `DOLocationID` | `INT` | `dropoff_location_id` | `VARCHAR` |
| `payment_type` | `INT` | `payment_type_id` | `VARCHAR` |
| `store_and_fwd_flag` | `STRING` | `store_and_fwd_flag` | `VARCHAR` |
| `passenger_count` | `INT` | `passenger_count` | `INTEGER` |
| `trip_distance` | `FLOAT` | `trip_distance_miles` | `NUMERIC(18, 2)` |
| `fare_amount` | `FLOAT` | `fare_amount` | `NUMERIC(18, 2)` |
| `extra` | `FLOAT` | `extra_amount` | `NUMERIC(18, 2)` |
| `mta_tax` | `FLOAT` | `mta_tax_amount` | `NUMERIC(18, 2)` |
| `tip_amount` | `FLOAT` | `tip_amount` | `NUMERIC(18, 2)` |
| `tolls_amount` | `FLOAT` | `tolls_amount` | `NUMERIC(18, 2)` |
| `improvement_surcharge` | `FLOAT` | `improvement_surcharge_amount` | `NUMERIC(18, 2)` |
| `congestion_surcharge` | `FLOAT` | `congestion_surcharge_amount` | `NUMERIC(18, 2)` |
| `airport_fee` | `FLOAT` | `airport_fee_amount` | `NUMERIC(18, 2)` |
| `cbd_congestion_fee` | `FLOAT` | `cbd_congestion_fee_amount` | `NUMERIC(18, 2)` |
| `total_amount` | `FLOAT` | `total_amount` | `NUMERIC(18, 2)` |
| `tpep_pickup_datetime` | `VARIANT` | `pickup_at` | `TIMESTAMP_NTZ` |
| `tpep_dropoff_datetime` | `VARIANT` | `dropoff_at` | `TIMESTAMP_NTZ` |

### Dicionário de Mapeamento Técnico da Fonte Externa (`zones.csv`)

| Coluna Bruta (Origem) | Tipo Origem (CSV/Seed) | Coluna Padronizada (dbt) | Tipo Destino (Staging) |
| :--- | :--- | :--- | :--- |
| `LocationID` | `INT` | `location_id` | `VARCHAR` |
| `Borough` | `STRING` | `borough` | `VARCHAR` |
| `Zone` | `STRING` | `zone` | `VARCHAR` |
| `service_zone` | `STRING` | `service_zone` | `VARCHAR` |


### Dicionário de Códigos e Domínios (`Lookup Tables`)

Tradução oficial dos códigos numéricos da origem para criação de `seeds/` e validação via `accepted_values`. Na tabela `vendors`, foi incluída artificialmente a linha `-1` (`Null/Unknown`), que não vem dos dados naturais da origem e serve como tratamento de valores nulos na camada `staging`:

#### `seeds/vendors.csv`

| `vendor_id` | `vendor_name` |
| :--- | :--- |
| `1` | Creative Mobile Technologies, LLC |
| `2` | Curb Mobility, LLC |
| `6` | Myle Technologies Inc |
| `7` | Helix |
| `-1` | Null/Unknown |

#### `seeds/rate_codes.csv`

| `rate_code_id` | `rate_code_description` |
| :--- | :--- |
| `1` | Standard rate |
| `2` | JFK |
| `3` | Newark |
| `4` | Nassau or Westchester |
| `5` | Negotiated fare |
| `6` | Group ride |
| `99` | Null/Unknown |

#### `seeds/payment_types.csv`

| `payment_type_id` | `payment_type_description` |
| :--- | :--- |
| `0` | Flex Fare trip |
| `1` | Credit card |
| `2` | Cash |
| `3` | No charge |
| `4` | Dispute |
| `5` | Unknown |
| `6` | Voided trip |

#### `seeds/hours.csv`

| `hour_id` | `day_period` | `tariff_type` |
| :--- | :--- | :--- |
| `00` | Night | Overnight |
| `01` | Night | Overnight |
| `02` | Night | Overnight |
| `03` | Night | Overnight |
| `04` | Night | Overnight |
| `05` | Night | Overnight |
| `06` | Morning | Standard |
| `07` | Morning | Standard |
| `08` | Morning | Standard |
| `09` | Morning | Standard |
| `10` | Morning | Standard |
| `11` | Morning | Standard |
| `12` | Afternoon | Standard |
| `13` | Afternoon | Standard |
| `14` | Afternoon | Standard |
| `15` | Afternoon | Standard |
| `16` | Afternoon | Rush Hour |
| `17` | Afternoon | Rush Hour |
| `18` | Evening | Rush Hour |
| `19` | Evening | Rush Hour |
| `20` | Evening | Overnight |
| `21` | Evening | Overnight |
| `22` | Night | Overnight |
| `23` | Night | Overnight |


#### `seeds/zones.csv` (**Tabela Externa**)

- **Origem:** Arquivo oficial externo da TLC contendo as colunas `LocationID`, `Borough`, `Zone` e `service_zone` (não deve ser criado manualmente do zero, apenas importado).
- **Códigos Especiais Nativos:** Na coluna `LocationID`, o código `264` representa `Unknown` e o código `265` representa `Outside of NYC`.


---
## 2. Regras de Limpeza e Saneamento

### Camada `Staging`

#### `stg_nyc_taxi__yellow_trips.sql`

- Ler os dados brutos da fonte `{{ source('nyc_taxi', 'yellow_tripdata') }}`.
- Renomear e tipar as colunas de acordo com a seção `Dicionário de Mapeamento Técnico da Fonte Bruta (yellow_tripdata-<year>_<month>.parquet)`.
- Valores nulos na coluna `vendor_id` devem ser mapeados como `-1` (`Null/Unknown`).
- Valores nulos na coluna `rate_code_id` devem ser mapeados como `99` (`Null/Unknown`).
- Valores nulos na coluna `payment_type_id` devem ser mapeados como `5` (`Unknown`).
- Valores nulos na coluna `store_and_fwd_flag` devem ser mapeados como `u` (`Unknown`).
- Valores nulos nas colunas de taxas, pedágios e adicionais (`extra_amount`, `mta_tax_amount`, `tip_amount`, `tolls_amount`, `improvement_surcharge_amount`, `congestion_surcharge_amount`, `airport_fee_amount` e `cbd_congestion_fee_amount`) devem ser mapeados como `0`.
- Valores nulos nas colunas `fare_amount` e `total_amount` devem ser mantidos como `null`.
 Gerar chave substituta (`trip_id`) via `dbt_utils.generate_surrogate_key` **após** a tipagem (`CAST`) e o tratamento de nulos (`COALESCE`), combinando `vendor_id`, `pickup_at`, `dropoff_at`, `pickup_location_id`, `dropoff_location_id`, `trip_distance_miles` e `total_amount`.

#### `stg_nyc_taxi__zones.sql`

- Ler os dados estáticos da seed `{{ ref('zones') }}`.
- Renomear e tipar as colunas de acordo com a seção `Dicionário de Mapeamento Técnico da Fonte Externa (zones.csv)`.
- Aplicar `lower()` e `trim()` em todas as colunas textuais da tabela.
- Valores nulos ou strings `'n/a'` na coluna `service_zone` (presentes nos códigos `264` e `265`) devem ser padronizados como `'unknown'`.

### Camada  `Intermediate`

#### `stg_nyc_taxi__yellow_trips.sql`

- Ler os dados de `{{ ref('stg_nyc_taxi__yellow_trips') }}`
- linhas com o mesmo `trip_id` devem ser desduplicadas mantendo apenas 1 registro.



Critérios obrigatórios para considerar uma corrida válida para análises operacionais e financeiras:

- **Consistência Temporal:** Remover registros onde `dropoff_at <= pickup_at` ou com duração absurda (menor que 1 minuto ou maior que 24 horas).
- **Consistência Operacional:** Remover corridas com `trip_distance <= 0` ou `passenger_count <= 0` (ou `passenger_count is null`).
- **Consistência Financeira:** Remover estornos, disputas ou erros de taxímetro onde `fare_amount <= 0` ou `total_amount <= 0` (também desconsiderar pagamentos do tipo `'3'` No charge, `'4'` Dispute e `'6'` Voided trip nas métricas de receita).

---

## 4. Fórmulas Padrão de Métricas e KPIs

Utilizar exatamente estas definições ao criar colunas calculadas na `intermediate` ou `marts`:

- **Duração da Corrida (`trip_duration_minutes`):**
  `datediff('second', pickup_at, dropoff_at) / 60.0`
- **Velocidade Média (`avg_speed_mph`):**
  `trip_distance / nullif((trip_duration_minutes / 60.0), 0)`
- **Percentual de Gorjeta (`tip_percentage`):**
  `round((tip_amount / nullif(fare_amount, 0)) * 100, 2)`
  *(Nota de negócio: gorjetas pagas em dinheiro `payment_type_id = '2'` não são registradas no taxímetro e aparecem como `0.00`).*
- **Receita Base do Motorista (`driver_gross_revenue`):**
  `fare_amount + tip_amount`
- **Total de Taxas e Pedágios (`total_fees_and_tolls`):**
  `extra + mta_tax + tolls_amount + improvement_surcharge + congestion_surcharge + airport_fee`

---

## 5. Modelo Dimensional Esperado (`marts`)

- **`fct_trips`:** Tabela fato contendo `trip_id`, chaves estrangeiras (`vendor_id`, `rate_code_id`, `payment_type_id`, `pickup_location_id`, `dropoff_location_id`), timestamps (`pickup_at`, `dropoff_at`) e métricas da corrida.
- **`dim_zones`:** Dimensão geográfica (baseada na seed `taxi_zone_lookup`) com `location_id`, `borough`, `zone` e `service_zone`.
- **`dim_vendors`:** Dimensão de fornecedores de taxímetro (via seed).
- **`dim_rate_codes`:** Dimensão de tipos de tarifa (via seed).
- **`dim_payment_types`:** Dimensão de métodos de pagamento (via seed).

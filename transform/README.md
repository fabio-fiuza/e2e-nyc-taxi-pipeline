# Transformações do NYC Taxi

Projeto dbt local com o perfil `transform` e o banco `NYC_TAXI_DB` no Snowflake.

Para testar a conexão a partir desta pasta, execute `uv run --env-file ../.env dbt debug`.

## Staging

A source `nyc_taxi` registra as duas tabelas de `RAW` no banco do perfil ativo.

- `stg_nyc_taxi__yellow_trips` mantém uma linha por registro de `RAW_TAXI_TRIPS`. Os horários são inteiros em microssegundos no VARIANT. O teste de unicidade de `trip_id` gera aviso até a deduplicação em intermediate.
- `stg_nyc_taxi__zones` lê a seed `zones`, importada do [CSV oficial da TLC](https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv). O teste `zones_match_raw` compara os quatro campos da seed com `RAW_TAXI_ZONES` antes da normalização. Ao atualizar o cadastro, use a mesma versão nas duas cargas.

Para carregar as cinco seeds em `SEEDS`, criar as views em `STAGING` e testar as relações, execute em `transform/`:

```sh
uv run --env-file ../.env dbt deps
uv run --env-file ../.env dbt build
```

## Seeds de referência

Os dicionários de [domínio](../.agents/skills/nyc-taxi-domain-context/SKILL.md) são carregados em `SEEDS` com chaves `VARCHAR`.

| Seed | Chave | Linhas | Uso |
| --- | --- | ---: | --- |
| `vendors` | `vendor_id` | 5 | Fornecedor do taxímetro, incluindo o código desconhecido `-1`. |
| `rate_codes` | `rate_code_id` | 7 | Tarifa aplicada, incluindo o código desconhecido `99`. |
| `payment_types` | `payment_type_id` | 7 | Forma de pagamento, incluindo o código desconhecido `5`. |
| `hours` | `hour_id` | 24 | Período e faixa tarifária por hora local, de `00` a `23`. |

Para atualizar apenas esses dicionários e testar a integridade das referências na view de corridas já criada, execute em `transform/`:

```sh
uv run --env-file ../.env dbt seed --select vendors rate_codes payment_types hours
uv run --env-file ../.env dbt test --select vendors rate_codes payment_types hours
```

Ao alterar o conjunto de códigos, revise os valores aceitos em `seeds/_seeds.yml` e as contagens em `tests/reference_seed_counts.sql`.

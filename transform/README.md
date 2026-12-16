# Transformações do NYC Taxi

Projeto dbt local com o perfil `transform` e o banco `NYC_TAXI_DB` no Snowflake.

Para testar a conexão a partir desta pasta, execute `uv run --env-file ../.env dbt debug`.

## Staging

A source `nyc_taxi` registra as duas tabelas de `RAW` no banco do perfil ativo.

- `stg_nyc_taxi__yellow_trips` mantém uma linha por registro de `RAW_TAXI_TRIPS`. Os horários são inteiros em microssegundos no VARIANT. O teste de unicidade de `trip_id` gera aviso até a deduplicação em intermediate.
- `stg_nyc_taxi__zones` lê a seed `zones`, importada do [CSV oficial da TLC](https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv). O teste `zones_match_raw` compara os quatro campos da seed com `RAW_TAXI_ZONES` antes da normalização. Ao atualizar o cadastro, use a mesma versão nas duas cargas.

Para carregar a seed, criar as views em `STAGING` e testar as relações, execute em `transform/`:

```sh
uv run --env-file ../.env dbt deps
uv run --env-file ../.env dbt build --select "source:nyc_taxi+" "zones+"
```

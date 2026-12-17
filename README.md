# NYC Yellow Taxi Data Pipeline

Pipeline de engenharia de dados para carregar as corridas mensais de táxi amarelo e o cadastro de zonas de Nova York no Snowflake. A origem é a NYC Taxi and Limousine Commission (TLC), que distribui os arquivos Parquet e CSV pelo CloudFront.

O Python ingere o cadastro de zonas e um mês de corridas por execução e grava os arquivos na área de landing do S3. O Snowflake usa um external stage por prefixo e carrega os arquivos com `COPY INTO`. A execução das duas etapas é manual.

## Estrutura do repositório

| Caminho | Conteúdo |
| --- | --- |
| [`ingestion/`](ingestion/) | Script de ingestão, dependências em `pyproject.toml` e versões resolvidas em `uv.lock`. |
| [`infra/`](infra/) | Scripts SQL para criar os objetos do Snowflake e carregar as corridas. |
| [`transform/`](transform/README.md) | Projeto dbt com seeds, modelos e testes. |
| `.agents/` | Dicionário de dados e especificações de ingestão e modelagem do projeto. |

## Pré-requisitos

- Python 3.11 ou superior e `uv`.
- Um bucket S3 e credenciais AWS configuradas localmente. O perfil usado pelo Python precisa de `s3:ListBucket` nos dois prefixos e `s3:PutObject` nos arquivos. Um usuário IAM de leitura para o Snowflake precisa de `s3:GetBucketLocation`, `s3:ListBucket`, `s3:GetObject` e `s3:GetObjectVersion` no bucket ou prefixo correspondente.
- Uma conta Snowflake com acesso à role `SYSADMIN` para criar e operar os objetos.

## Ingestão do CloudFront para o S3

O [script de ingestão](ingestion/ingest_nyc_taxi_to_s3.py) lê o `.env` na raiz. Variáveis já exportadas no terminal têm precedência sobre os valores do arquivo.

| Variável | Exemplo | Uso |
| --- | --- | --- |
| `AWS_PROFILE` | `nyc-taxi-ingestion` | Perfil local usado pelo boto3, quando aplicável. |
| `AWS_DEFAULT_REGION` | `us-east-2` | Região da configuração AWS local. |
| `S3_BUCKET_NAME` | `meu-bucket` | Bucket de destino. Pode ser informado também por `--bucket`. |
| `S3_LANDING_PREFIX` | `landing/nyc_taxi/yellow_trips` | Prefixo das corridas. Pode ser informado também por `--prefix`. |
| `YELLOW_TRIPS_DATASET_NAME` | `yellow_tripdata` | Nome usado para localizar o arquivo na origem e construir a chave no S3. |
| `NYC_TAXI_TRIPS_BASE_URL` | `https://d37ci6vzurychx.cloudfront.net/trip-data` | URL base dos arquivos públicos da TLC. |
| `NYC_TAXI_ZONES_URL` | `https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv` | Origem do CSV de zonas (opcional, exemplo padrão). |
| `S3_ZONES_PREFIX` | `landing/zones` | Prefixo das zonas (opcional, exemplo padrão). |

Na raiz do repositório, rode o exemplo para janeiro de 2026:

```sh
uv run --project ingestion --locked python ingestion/ingest_nyc_taxi_to_s3.py --year 2026 --month 1
```

O script verifica `landing/zones/taxi_zone_lookup.csv` antes das corridas. Se o objeto já existe, pula o download. Para ingerir somente as zonas, sem ano ou mês, execute o comando abaixo. Acrescente `--force` para atualizar apenas o CSV.

```sh
uv run --project ingestion --locked python ingestion/ingest_nyc_taxi_to_s3.py --zones-only
```

Para as corridas, a origem usa o nome `yellow_tripdata_2026-01.parquet`. A chave correspondente no S3 é:

```text
landing/nyc_taxi/yellow_trips/year=2026/month=01/yellow_tripdata-2026-01.parquet
```

- O download usa streaming para um arquivo temporário, com até quatro tentativas para falhas transitórias e espera exponencial entre tentativas. Os timeouts padrão são 10 segundos para conexão e 60 segundos para leitura. Ajuste-os com `--connect-timeout` e `--read-timeout`.
- Uma resposta HTTP 404 gera um aviso e encerra a ingestão daquele mês sem upload. Antes do upload, o script verifica o tamanho mínimo e a assinatura `PAR1` no início e no fim do arquivo.
- A ingestão pula arquivos que já existem no S3. O upload condicional também evita sobrescrever o destino quando duas execuções tentam enviar a mesma chave. Use `--force` quando quiser substituir todos os arquivos selecionados, incluindo as zonas.

## Infraestrutura e carga no Snowflake

Execute os scripts na ordem abaixo no Snowsight com a role `SYSADMIN`. Se os objetos já existirem, execute a partir da etapa que precisa. O script de carga também pode ser rodado pelo Snowflake CLI com uma conexão configurada.

| Script | Função |
| --- | --- |
| [`01_create_warehouse.sql`](infra/01_create_warehouse.sql) | Cria `NYC_TAXI_WH` como X-Small, inicialmente suspenso, com retomada automática e suspensão após 60 segundos de inatividade. |
| [`02_create_database_and_schema.sql`](infra/02_create_database_and_schema.sql) | Cria o banco `NYC_TAXI_DB` e os schemas `RAW`, `SEEDS`, `STAGING`, `INTERMEDIATE` e `MARTS`. |
| [`03_create_stage_and_file_format.sql`](infra/03_create_stage_and_file_format.sql) | Cria os formatos Parquet e CSV e os stages `NYC_TAXI_YELLOW_STAGE` e `NYC_TAXI_ZONES_STAGE`. Cada `LIST` verifica o acesso ao respectivo prefixo. |
| [`04_create_table.sql`](infra/04_create_table.sql) | Cria `RAW_TAXI_TRIPS` e `RAW_TAXI_ZONES` no schema `NYC_TAXI_DB.RAW`. |
| [`05_load_yellow_tripdata.sql`](infra/05_load_yellow_tripdata.sql) | Carrega no RAW os Parquets elegíveis de todos os anos e meses disponíveis no stage. |
| [`06_load_taxi_zones.sql`](infra/06_load_taxi_zones.sql) | Valida e substitui o cadastro de zonas a partir de `landing/zones/taxi_zone_lookup.csv`. |

No script `03`, confira se as URLs apontam para os prefixos da ingestão. Ambos os stages usam as credenciais do usuário IAM de leitura. Preencha `<AWS_KEY_ID>` e `<AWS_SECRET_KEY>` somente na cópia do SQL no editor privado do Snowflake. Para credenciais temporárias, inclua `AWS_TOKEN` no bloco `CREDENTIALS`. Mantenha os valores reais fora do Git.

### Carga de zonas

Execute o script `06` inteiro na mesma sessão na primeira carga e quando o CSV mudar. As cargas `05` e `06` são independentes. O formato CSV lê os nomes do cabeçalho e aceita campos entre aspas. A carga preserva os quatro campos da TLC, inclusive os valores `N/A`, e acrescenta `source_filename` e `loaded_at`.

O script carrega uma tabela temporária e exige uma linha por `LocationID` de 1 a 265 antes de executar `INSERT OVERWRITE`. Se a TLC alterar esse conjunto de IDs, revise a validação. Uma falha na leitura ou validação mantém o cadastro anterior. A consulta final deve retornar 265 linhas e 265 IDs distintos.

### Carga de corridas

O `PATTERN` seleciona arquivos mensais no caminho `year=AAAA/month=MM/yellow_tripdata-AAAA-MM.parquet`. O Snowflake mapeia as colunas pelo nome sem diferenciar maiúsculas e minúsculas, preenche com `NULL` as colunas ausentes no Parquet e aborta a instrução se houver erro na carga. O resultado do `COPY INTO` informa o status e a quantidade de linhas por arquivo.

A tabela RAW preserva os nomes das colunas de origem e armazena as datas de embarque e desembarque como `VARIANT`. Ela tem duas colunas de rastreabilidade, `source_filename` para o arquivo de origem e `loaded_at` para o horário de início da leitura. Nesta etapa, cada linha corresponde a um registro bruto e ainda não recebe `trip_id`.

Na execução seguinte, o Snowflake usa o histórico da tabela para pular arquivos inalterados que já carregou. Os metadados de carga expiram após 64 dias. Quando o status de um arquivo antigo se torna incerto, ele é pulado por padrão. Se um arquivo já carregado for sobrescrito com `--force` no S3, trate a recarga como substituição das linhas daquele arquivo na tabela.

### Verificar o acesso e atualizar as credenciais do stage

```sql
LIST @NYC_TAXI_DB.RAW.NYC_TAXI_YELLOW_STAGE;
LIST @NYC_TAXI_DB.RAW.NYC_TAXI_ZONES_STAGE;
```

Se o ID da chave for rejeitado, confira se ela está ativa no IAM e atualize o stage existente com `ALTER STAGE ... SET CREDENTIALS`. Executar novamente o `CREATE STAGE IF NOT EXISTS` preserva as credenciais que já estão no stage.

```sql
ALTER STAGE NYC_TAXI_DB.RAW.NYC_TAXI_YELLOW_STAGE SET
    CREDENTIALS = (
        AWS_KEY_ID = '<AWS_KEY_ID>'
        AWS_SECRET_KEY = '<AWS_SECRET_KEY>'
    );
```

Se o stage funcional ainda estiver com o nome anterior, verifique os nomes existentes com `SHOW STAGES IN SCHEMA NYC_TAXI_DB.RAW;` e migre com `ALTER STAGE ... RENAME TO`. O nome de destino precisa estar livre.

## Modelagem com dbt

As regras de negócio e os contratos de dados estão documentados na `.agents/`. O projeto inclui seeds, views de staging e a tabela de viagens validadas na intermediate. A camada de marts publica um esquema estrela para análise.

| Camada | Escopo |
| --- | --- |
| Seeds | Carregar os cinco CSVs de referência no schema `SEEDS`. |
| Staging | Declarar a fonte lógica `source('nyc_taxi', 'yellow_tripdata')` com o identificador físico `RAW_TAXI_TRIPS`, padronizar nomes e tipos e gerar `trip_id`. |
| Intermediate | Validar as corridas, calcular métricas derivadas e manter uma linha por `trip_id` em `int_trips_validated`. |
| Marts | Construir `fct_trips` no grão de uma corrida válida e as dimensões de datas, zonas, fornecedores, tarifas, tipos de pagamento e horas. |

O `trip_id` é uma chave substituta gerada por `dbt_utils.generate_surrogate_key` após a tipagem e o tratamento de nulos. A chave combina fornecedor, datas de embarque e desembarque, zonas de origem e destino, distância e valor total. A view `STAGING.STG_NYC_TAXI__ZONES` usa `{{ ref('zones') }}` para ler `SEEDS.ZONES`. A tabela `RAW_TAXI_ZONES` mantém a cópia bruta para conferência. Ao atualizar o lookup, sincronize a seed com a mesma versão do arquivo.

O [roteiro de profiling](docs/data-quality/trip-data-profiling.md#roteiro-de-profiling) reúne as 14 etapas, as consultas de reprodução e as decisões de negócio e os resultados simulados.

### Viagens validadas

O modelo privado [int_trips_validated](transform/models/intermediate/int_trips_validated.sql) materializa uma tabela em `NYC_TAXI_DB.INTERMEDIATE`. Com as seeds e a staging atualizadas, execute na pasta `transform/`.

```sh
uv run --env-file ../.env dbt build --select int_trips_validated
```

A [seleção de viagens](transform/macros/trip_profiling.sql) é compartilhada com as análises 13 e 14. A tabela mantém uma linha por `trip_id`, datas em `YYYYMMDD` e horas em `HH24`. O mês de origem e os pedágios permitem auditar a janela temporal e as taxas. Os testes verificam a unicidade da chave e os [contratos das métricas](transform/tests/assert_int_trips_validated_contract.sql). As coberturas são calculadas por recorte, depois da deduplicação.

### Esquema estrela e consumo no Streamlit

Os [modelos de marts](transform/models/marts/) ficam diretamente em um único diretório porque há um domínio. O dbt recria sete tabelas em `NYC_TAXI_DB.MARTS`, sem clustering explícito. Os [contratos](transform/models/marts/_marts__models.yml) fixam as colunas e os tipos. Com a intermediate e as referências atualizadas, execute em `transform/`.

```sh
uv run --env-file ../.env dbt build --select marts
```

A [fato](transform/models/marts/fct_trips.sql) mantém uma linha por `trip_id` e reutiliza os cálculos da intermediate. O mês do arquivo e o pedágio isolado ficam na intermediate para auditoria. As dimensões usam chaves naturais e SCD tipo 1. Ao corrigir um nome, o novo valor aparece também nas consultas de viagens antigas.

| Dimensão | Chaves na fato | Uso |
| --- | --- | --- |
| `dim_dates` | `pickup_date_key`, `dropoff_date_key` | Uma linha por dia de 1º de janeiro do ano do primeiro embarque até 31 de dezembro do ano do último desembarque. Segunda-feira vale 1 e domingo vale 7. |
| `dim_hours` | `pickup_hour_id`, `dropoff_hour_id` | 24 horas de 00 a 23. A faixa tarifária é indicativa. |
| `dim_zones` | `pickup_location_id`, `dropoff_location_id` | Origem e destino da viagem. |
| `dim_vendors` | `vendor_id` | Fornecedor do taxímetro. |
| `dim_rate_codes` | `rate_code_id` | Tarifa aplicada. |
| `dim_payment_types` | `payment_type_id` | Forma de pagamento. |

O [BI planejado em Streamlit](docs/streamlit.md) poderá consultar cada dimensão compartilhada duas vezes com aliases para embarque e desembarque. Calcule as coberturas de passageiros, distância, taxas e receita estimada no recorte filtrado com `100.0 * count(coluna) / nullif(count(*), 0)`. Preserve as corridas com medidas desconhecidas no denominador.

Os [contratos aprovados de demanda](docs/kpis/demanda.md) definem o período de embarque, os filtros e as comparações mensais para o Streamlit. A [proposta de indicadores financeiros](docs/kpis/financeiro.md) inclui cálculos e coberturas validados no Snowflake.

### Qualidade financeira

A staging preserva a diferença entre taxa estadual de congestionamento (NYS) nula e zero informado. O teste de completude permite ausência apenas em Flex Fare. As [macros financeiras](transform/macros/fees_and_tolls.sql) implementam A+ e a estratégia 4 na análise 08 e na intermediate. O [contrato financeiro](docs/data-quality/trip-data-profiling.md#contrato-financeiro-aprovado) define a publicação de `total_fees_and_tolls` e o cálculo agregado de `fees_coverage_pct`. Quando a soma não concilia, a corrida permanece disponível para as demais métricas.

## Licença

[MIT](LICENSE)

# NYC Yellow Taxi Data Pipeline

Pipeline de engenharia de dados para carregar os registros mensais de corridas de táxi amarelo de Nova York no Snowflake. A origem é a NYC Taxi and Limousine Commission (TLC), que distribui os arquivos Parquet pelo CloudFront.

O Python baixa um mês por execução e grava o arquivo na área de landing do S3. O Snowflake lê essa área por um external stage e carrega os arquivos disponíveis em `NYC_TAXI_DB.RAW.RAW_TAXI_TRIPS` com `COPY INTO`. A execução das duas etapas é manual.

## Estrutura do repositório

| Caminho | Conteúdo |
| --- | --- |
| [`ingestion/`](ingestion/) | Script de ingestão, dependências em `pyproject.toml` e versões resolvidas em `uv.lock`. |
| [`infra/`](infra/) | Scripts SQL para criar os objetos do Snowflake e carregar as corridas. |
| `.agents/` | Dicionário de dados e especificações de ingestão e modelagem do projeto. |

## Pré-requisitos

- Python 3.11 ou superior e `uv`.
- Um bucket S3 e credenciais AWS configuradas localmente. O perfil usado pelo Python precisa de `s3:ListBucket` no prefixo e `s3:PutObject` nos arquivos. Um usuário IAM de leitura para o Snowflake precisa de `s3:GetBucketLocation`, `s3:ListBucket`, `s3:GetObject` e `s3:GetObjectVersion` no bucket ou prefixo correspondente.
- Uma conta Snowflake com acesso à role `SYSADMIN` para criar e operar os objetos.

## Ingestão do CloudFront para o S3

O [script de ingestão](ingestion/ingest_yellow_tripdata_to_s3.py) lê o `.env` na raiz. Variáveis já exportadas no terminal têm precedência sobre os valores do arquivo.

| Variável | Exemplo | Uso |
| --- | --- | --- |
| `AWS_PROFILE` | `nyc-taxi-ingestion` | Perfil local usado pelo boto3, quando aplicável. |
| `AWS_DEFAULT_REGION` | `us-east-2` | Região da configuração AWS local. |
| `S3_BUCKET_NAME` | `meu-bucket` | Bucket de destino. Pode ser informado também por `--bucket`. |
| `S3_LANDING_PREFIX` | `landing/nyc_taxi/yellow_trips` | Prefixo do dataset. Pode ser informado também por `--prefix`. |
| `YELLOW_TRIPS_DATASET_NAME` | `yellow_tripdata` | Nome usado para localizar o arquivo na origem e construir a chave no S3. |
| `NYC_TAXI_TRIPS_BASE_URL` | `https://d37ci6vzurychx.cloudfront.net/trip-data` | URL base dos arquivos públicos da TLC. |

Na raiz do repositório, rode o exemplo para janeiro de 2026:

```sh
uv run --project ingestion --locked python ingestion/ingest_yellow_tripdata_to_s3.py --year 2026 --month 1
```

A origem usa o nome `yellow_tripdata_2026-01.parquet`. A chave correspondente no S3 é:

```text
landing/nyc_taxi/yellow_trips/year=2026/month=01/yellow_tripdata-2026-01.parquet
```

- O download usa streaming para um arquivo temporário, com até quatro tentativas para falhas transitórias e espera exponencial entre tentativas. Os timeouts padrão são 10 segundos para conexão e 60 segundos para leitura. Ajuste-os com `--connect-timeout` e `--read-timeout`.
- Uma resposta HTTP 404 gera um aviso e encerra a ingestão daquele mês sem upload. Antes do upload, o script verifica o tamanho mínimo e a assinatura `PAR1` no início e no fim do arquivo.
- A ingestão pula arquivos que já existem no S3. O upload condicional também evita sobrescrever o destino quando duas execuções tentam enviar a mesma chave. Use `--force` quando quiser substituir o objeto.

## Infraestrutura e carga no Snowflake

Execute os scripts na ordem abaixo no Snowsight com a role `SYSADMIN`. Se os objetos já existirem, execute a partir da etapa que precisa. O script de carga também pode ser rodado pelo Snowflake CLI com uma conexão configurada.

| Script | Função |
| --- | --- |
| [`01_create_warehouse.sql`](infra/01_create_warehouse.sql) | Cria `NYC_TAXI_WH` como X-Small, inicialmente suspenso, com retomada automática e suspensão após 60 segundos de inatividade. |
| [`02_create_database_and_schema.sql`](infra/02_create_database_and_schema.sql) | Cria o banco `NYC_TAXI_DB` e o schema `RAW`. |
| [`03_create_stage_and_file_format.sql`](infra/03_create_stage_and_file_format.sql) | Cria o formato Parquet `NYC_TAXI_PARQUET_FORMAT` e o external stage `NYC_TAXI_YELLOW_STAGE`. O `LIST` no final verifica o acesso. |
| [`04_create_table.sql`](infra/04_create_table.sql) | Cria a tabela `NYC_TAXI_DB.RAW.RAW_TAXI_TRIPS`. |
| [`05_load_yellow_tripdata.sql`](infra/05_load_yellow_tripdata.sql) | Carrega no RAW os Parquets elegíveis de todos os anos e meses disponíveis no stage. |

No script `03`, confira se a URL aponta para o mesmo bucket e prefixo usados na ingestão. O stage usa as credenciais do usuário IAM de leitura. Preencha `<AWS_KEY_ID>` e `<AWS_SECRET_KEY>` somente na cópia do SQL no editor privado do Snowflake. Para credenciais temporárias, inclua `AWS_TOKEN` no bloco `CREDENTIALS`. Mantenha os valores reais fora do Git.

### Como a carga funciona

O `PATTERN` seleciona arquivos mensais no caminho `year=AAAA/month=MM/yellow_tripdata-AAAA-MM.parquet`. O Snowflake mapeia as colunas pelo nome sem diferenciar maiúsculas e minúsculas, preenche com `NULL` as colunas ausentes no Parquet e aborta a instrução se houver erro na carga. O resultado do `COPY INTO` informa o status e a quantidade de linhas por arquivo.

A tabela RAW preserva os nomes das colunas de origem e armazena as datas de embarque e desembarque como `VARIANT`. Ela tem duas colunas de rastreabilidade, `source_filename` para o arquivo de origem e `loaded_at` para o horário de início da leitura. Nesta etapa, cada linha corresponde a um registro bruto e ainda não recebe `trip_id`.

Na execução seguinte, o Snowflake usa o histórico da tabela para pular arquivos inalterados que já carregou. Os metadados de carga expiram após 64 dias. Quando o status de um arquivo antigo se torna incerto, ele é pulado por padrão. Se um arquivo já carregado for sobrescrito com `--force` no S3, trate a recarga como substituição das linhas daquele arquivo na tabela.

### Verificar o acesso e atualizar as credenciais do stage

```sql
LIST @NYC_TAXI_DB.RAW.NYC_TAXI_YELLOW_STAGE;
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

## Modelagem planejada

As regras de negócio e os contratos de dados estão documentados na `.agents/`. Os modelos dbt, as seeds e a orquestração estão previstos.

| Camada | Escopo |
| --- | --- |
| Staging | Declarar a fonte lógica `source('nyc_taxi', 'yellow_tripdata')` com o identificador físico `RAW_TAXI_TRIPS`, padronizar nomes e tipos e gerar `trip_id`. |
| Intermediate | Validar as corridas, calcular métricas derivadas e manter uma linha por `trip_id` em `int_trips_validated`. |
| Marts | Construir `fct_trips` no grão de uma corrida válida e as dimensões de datas, zonas, fornecedores, tarifas, tipos de pagamento e horas. |

O `trip_id` está previsto como uma chave substituta gerada por `dbt_utils.generate_surrogate_key` após a tipagem e o tratamento de nulos. A chave combina fornecedor, datas de embarque e desembarque, zonas de origem e destino, distância e valor total. O catálogo de zonas da TLC e os demais lookups entram como seeds.

## Licença

[MIT](LICENSE)

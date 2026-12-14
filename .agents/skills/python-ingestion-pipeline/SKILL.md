---
name: python-ingestion-pipeline
description: Define padrões e regras para criar ou revisar scripts Python de ingestão dos dados para um bucket S3.
---

# Python Ingestion Pipeline

## 1. Padrões de Ingestão em Python para um bucket S3

### Stack e Execução

- Dependências devem ser gerenciadas utilizando `pyproject.toml`.
- Scripts devem ser executados utilizando `uv`.
- Utilizar `type hints` em todas as funções públicas e helpers, incluindo retorno explícito.
- Carregue configurações (bucket S3, prefixo, ano/mês alvo, timeouts) via variáveis de ambiente ou argumentos de CLI (`argparse` / `typer`). Nunca utilizar hardcode para credenciais AWS ou nomes de bucket fixos espalhados pelo código.

### Estrutura e particionamento no S3

- Organizar os objetos no S3 da `Landing Zone` usando particionamento por chave/valor em pastas no formato: `<prefix>/<dataset>/year=<YYYY>/month=<MM>/<dataset>-<YYYY>-<MM>.parquet`
- A responsabilidade da ingestão é estrita à `Landing Zone`; não aplicar transformações analíticas de negócio na ingestão.
- Transformações analíticas de negócio são feitas pelo `dbt` no `Snowflake`.

### Idempotência e Resiliência

- Arquivos que tiverem download solicitado só devem ser baixados se, após verificação no S3 (`head_object`), o arquivo `<dataset>-<YYYY>-<MM>.parquet` não existir, ou se for explicitamente forçado (`--force`).
- Deve ser configurado um `timeout` explícito, mecanismo de `retry` e _backoff_ exponencial para falhas transitórias (`429`, `500`, `502`, `503`, `504`).
- Meses ainda não publicados na origem (`404`) devem ter um `WARNING` registrado de forma clara.
- Deve ser feito o download do arquivo em diretório temporário (`tempfile` / `/tmp`) e o arquivo removido após confirmação de upload no S3.

## Logging e Qualidade de Código

- Deve ser utilizada a biblioteca `loguru` em código de pipeline, mantendo formato de log consistente (`timestamp`, `nível`, `mensagem`).
- Deve-se garantir que o código passe sem erros em `ruff check` e `ruff format --check`.

---
name: dbt-architecture-standards
description: Define padrões de arquitetura modular (Staging, Intermediate e Marts), convenções de nomenclatura, testes obrigatórios, documentação e otimização para projetos dbt Core no Snowflake.
---

# dbt Architecture Standards

Objetivo principal: construir um arco de dados (origem para negócio) em camadas modulares, mantendo cada regra em um único lugar.

## 1. Estrutura da pasta `models/`

```text
models/
├── staging/
│   ├── _<sistema>__sources.yml
│   ├── _<sistema>__models.yml
│   └── stg_<sistema>__<entidade>.sql
├── intermediate/
│   └── <dominio>/
│       ├── _int_<dominio>__models.yml
│       └── int_<entidade>_<verbo>.sql
└── marts/
    └── <dominio>/
        ├── _<dominio>__models.yml
        ├── fct_<evento>.sql
        └── dim_<entidade>.sql
```

### Regras Gerais

#### Estilo SQL e Modelagem

- **Estrutura com CTEs:** Organize todos os arquivos `.sql` utilizando **CTEs lógicas** em bloco (ex: `imports` -> `transformações` -> `final` -> `select * from final`) e nunca utilize `subqueries`.
- **Nomenclatura de Colunas:** Todas as colunas devem ser padronizadas no formato `snake_case` minúsculo.
- **Padrão e Tipagem de Chaves:** Chaves primárias e estrangeiras devem seguir o formato `<entidade>_id` e ser mantidas no tipo `VARCHAR` (no Snowflake).
- **Linhagem (`source` vs `ref`):** Apenas a camada `staging` pode ler de `{{ source() }}`. Todas as camadas seguintes (`intermediate` e `marts`) devem ler exclusivamente de `{{ ref() }}`.

#### Documentação e Testes (`_models.yml`)

- Iniciar todos os arquivos `.yml` com `version: 2`.
- O `name` declarado no bloco `models` deve ser **idêntico** ao nome do arquivo `.sql` correspondente.
- Todo modelo deve conter uma `description` curta explicando seu propósito e sua granularidade (_grain_).
- Cada coluna declarada em `columns` deve conter `name`, `description` e `tests` (quando aplicável).
- **Integridade de Chave Primária:** Aplicar os testes `unique` e `not_null` na chave primária de 100% dos modelos.

---

### Regras Específicas por Camada

#### Camada Staging (`models/staging/`)

##### `stg_<sistema>__<entidade>.sql`

- **Materialização padrão:** `view`.
- **Relação 1:1:** Crie exatamente um modelo `stg_<sistema>__<entidade>.sql` para cada tabela declarada no arquivo `_<sistema>__sources.yml`.
- **Tipagem e Limpeza:** Converta todas as chaves (primárias, estrangeiras e compostas) para `VARCHAR`. Para dados textuais, utilize `trim()` e `lower()`.
- **Surrogate Keys:** Para tabelas com chaves primárias compostas, crie uma `surrogate key` chamada `<entidade>_id` (caso não haja uma `<entidade>_id` nativa) ou `<entidade>_key` (caso coexista com um ID natural).
- **Proibições:** Não realize `JOINs`, agregações (`GROUP BY`) ou filtros de regra de negócio (`WHERE`) nessa camada.

##### `_<sistema>__models.yml`

- A `description` do modelo deve mencionar também a origem dos dados.
- Aplicar `not_null` em chaves estrangeiras críticas e datas de evento.
- Aplicar `accepted_values` em colunas categóricas e `relationships` quando apontar para tabelas estáveis na pasta `seeds`.

---

#### Camada Intermediate (`models/intermediate/<dominio>/`)

##### `int_<entidade>_<verbo>.sql`

- **Materialização padrão:** `table`.
- **Organização por Domínio:** Os arquivos são agrupados por domínio de negócio, e não mais pelo sistema de origem.
- **Uso Sob Demanda:** Crie apenas quando houver regras de negócio complexas, reuso de lógica ou mudança de granularidade.
- **Nomenclatura:** Use a entidade no plural seguida de um verbo no particípio em inglês que descreva a ação (ex: `int_trips_enriched.sql`).
- **Transformações:** É o local ideal para realizar `JOINs`, desduplicações, pivoteamentos, agregações (`GROUP BY`), cálculos intermediários e filtros de regra de negócio (`WHERE`).
- **Novas Chaves:** Caso ocorra `UNION ALL` entre fontes ou mudança de granularidade, gere uma nova `surrogate key` no tipo `VARCHAR`.

##### `_int_<dominio>__models.yml`

- Configurar `access: private` dentro de `config` para impedir que ferramentas de BI ou equipes externas consumam tabelas intermediárias diretamente.
- Reforçar `unique` e `not_null` na chave primária sempre que houver alteração de granularidade (`JOINs` ou `GROUP BY`) e `not_null` em métricas calculadas críticas.

---

#### Camada Marts (`models/marts/<dominio>/`)

##### `fct_<evento>.sql`

- **Materialização padrão:** `table`.
- Representa eventos, ocorrências ou transações do negócio registradas ao longo do tempo.
- Contém apenas chaves estrangeiras (`<entidade>_id`), timestamps de evento e métricas numéricas quantitativas.
- Evite repetir textos descritivos longos; mantenha a lógica SQL enxuta (extraia `JOINs` complexos para a `intermediate`).

##### `dim_<entidade>.sql`

- **Materialização padrão:** `table`.
- Representa os substantivos e o contexto descritivo do negócio (quem, onde, o quê).
- Contém a chave primária única (`<entidade>_id`) e atributos descritivos ou categóricos para filtrar e agrupar métricas no BI.
- Pode ler diretamente de `staging` ou `seeds` caso não exija transformações intermediárias.

##### `_<dominio>__models.yml`

- Configurar `access: public` e `contract: {enforced: true}` dentro de `config` para proteger os modelos finais contra quebras de esquema.
- Declarar obrigatoriamente o `data_type` exato do Snowflake (ex: `varchar`, `timestamp_ntz`, `numeric`) em todas as colunas.
- Aplicar `relationships` nas chaves estrangeiras da tabela fato apontando para suas dimensões (`dim_<entidade>`) e `accepted_values` em colunas categóricas críticas.

---

## 2. Estrutura do Arquivo `dbt_project.yml`

```yaml
name: <nome_do_projeto>
version: <versao_do_projeto>
config-version: 2

profile: <nome_do_profile> # Deve ser o mesmo nome configurado no profiles.yml

model-paths: ["models"]
analysis-paths: ["analyses"]
test-paths: ["tests"]
seed-paths: ["seeds"]
macro-paths: ["macros"]
snapshot-paths: ["snapshots"]

models:
  <nome_do_projeto>:
    staging:
      +materialized: view
    intermediate:
      +materialized: table
    marts:
      +materialized: table

seeds:
  <nome_do_projeto>:
    +quote_columns: false # Evita colunas case-sensitive com aspas duplas no Snowflake
    <nome_da_seed>:
      +column_types:
        <coluna_chave>: varchar
```

---

## 3. Validação e CI/CD

### Fluxo de Execução

Os comandos abaixo devem ser executados em ordem para validar alterações antes de abrir um Pull Request:

**1. Instalar pacotes**

```bash
dbt deps
```

**2. Carregar tabelas estáticas (`seeds/`)**

```bash
dbt seed --full-refresh
```

**3. Construir e testar modelos modificados e seus dependentes**

```bash
dbt build --select +<nome_do_modelo>
```

_(Obs: Para rodar o pipeline inteiro, utilize apenas `dbt build`)._

### Revisão

Antes de finalizar qualquer entrega no projeto, valide os itens abaixo:

- [ ] **Compilação:** `dbt parse` e `dbt compile` executam sem erros de sintaxe Jinja ou referências quebradas.
- [ ] **Linhagem:** Apenas modelos `stg_` utilizam `source()`; modelos `int_`, `fct_` e `dim_` utilizam exclusivamente `ref()`.
- [ ] **Tipagem Snowflake:** Todas as chaves (`<entidade>_id` e `surrogate keys`) estão tipadas como `VARCHAR`.
- [ ] **Contratos (`marts`):** Todos os modelos finais possuem `contract: {enforced: true}`, `access: public` e `data_type` declarado em 100% das colunas.
- [ ] **Testes:** `dbt test` passa com 0 erros (`unique` e `not_null` presentes nas chaves primárias de todas as camadas).
- [ ] **Documentação:** Todos os modelos e colunas possuem `description` preenchida nos arquivos `_models.yml`.

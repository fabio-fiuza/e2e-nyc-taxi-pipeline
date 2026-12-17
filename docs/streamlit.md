# Páginas planejadas para o Streamlit

A definição de novos KPIs está em pausa. A primeira página recomendada usa os seis [indicadores de demanda aprovados](kpis/demanda.md). Os [indicadores financeiros](kpis/financeiro.md) seguem como proposta.

| Página | Pergunta central | Escopo previsto |
| --- | --- | --- |
| Executive Overview · Visão executiva | Como evoluíram o volume e os valores movimentados? | Resumo dos indicadores de demanda e financeiros após aprovação dos contratos correspondentes. |
| Demand Analysis · Análise de demanda | Quando se concentram os embarques e como varia o ritmo diário? | Primeira página sugerida. Tendência mensal, dias da semana e horários de pico. |
| Financial Analysis · Análise financeira | Quanto os passageiros pagam e quanto corresponde à receita estimada dos motoristas? | Tarifas, receitas, taxas, gorjetas e cobertura dos valores. |
| Geographic Analysis · Análise geográfica | Quais zonas e rotas concentram as viagens? | Mapas, origens, destinos e rotas. |
| Data Quality · Qualidade dos dados | Quais métricas têm informação disponível no recorte? | Cobertura das medidas, limitações e diferenças por fornecedor e pagamento. |

## Primeira página sugerida — Análise de demanda

- **Resumo do período** com total de corridas (D01), média diária (D02) e hora de pico (D06).
- **Evolução mensal** com volume e média diária em gráficos alinhados. Exibir as duas variações mensais (D03 e D04) junto aos meses comparados para identificar o efeito da duração de cada mês.
- **Mapa de calor** com a média de embarques por dia da semana e hora (D05). Mostrar o número de dias considerados ao passar o cursor.
- **Filtros** por período de embarque e zona de origem. Aplicar as regras de cobertura e dias sem corridas do contrato de demanda.

O roteiro registra o escopo futuro. A ordem das demais páginas permanece em aberto.

## Etapa 1 — Conexão local

Na raiz do projeto, use as variáveis do dbt descritas em [um exemplo de configuração](../.env_example). A aplicação usa o schema MARTS independentemente do schema do dbt. Para escolher uma role de leitura já existente, defina `DASHBOARD_SNOWFLAKE_ROLE` no arquivo local `.env`. Sem essa opção, o teste local usa a role do dbt.

```sh
cd dashboard
uv sync --locked
uv run --env-file ../.env python -m tests.check_connection
uv run --env-file ../.env streamlit run app.py --server.address localhost
```

O teste acessa o Snowflake e pode ativar o warehouse. A página inicial verifica acesso a uma linha de FCT_TRIPS sem trazer atributos de viagens. O serviço usa a conexão nativa do Streamlit. O cache de resultados é compartilhado pela aplicação e dura 86.400 segundos por padrão. Configure `DASHBOARD_CACHE_TTL_SECONDS` com um inteiro positivo. O botão **Refresh data** limpa os resultados do serviço e executa a página novamente.

Para publicação futura, configure a seção `[connections.taxi]` nos segredos do Streamlit com account, user, password, role, database, warehouse e schema MARTS. Use credenciais próprias com leitura das tabelas necessárias e acesso ao warehouse. Não envie o arquivo .env local para a hospedagem. A presença de DBT_SNOWFLAKE_ACCOUNT seleciona a configuração local.

## Etapa 2 — Consultas de demanda

O [serviço de demanda](../dashboard/services/demand.py) combina [a base comum](../dashboard/queries/demand_base.sql) com cada consulta abaixo. O parâmetro `?` recebe os filtros serializados em JSON pela conexão nativa. Os três resultados usam o cache do serviço por consulta e combinação de filtros.

| Resultado | Consulta | Conteúdo |
| --- | --- | --- |
| overview | [Resumo](../dashboard/queries/demand_overview.sql) | D01, D02, D06, dias elegíveis e volume no pico. Horas empatadas aparecem separadas por vírgula. |
| monthly | [Série mensal](../dashboard/queries/demand_monthly.sql) | Volume, média diária, D03 e D04 sobre o mês calendário anterior completo. |
| heatmap | [Matriz](../dashboard/queries/demand_heatmap.sql) | D05 e número de dias por célula. |

Em `dashboard/`, execute `uv run --env-file ../.env python -m tests.check_demand` para conferir a carga de referência de janeiro a outubro de 2026. O teste consulta o Snowflake. Ao confirmar novas cargas, atualize `DASHBOARD_CONFIRMED_MONTHS` no ambiente com meses separados por vírgula no formato YYYY-MM e reinicie o servidor. O padrão cobre janeiro a outubro de 2026. Revise as referências numéricas após reingestões.

Exemplo de uso na futura página com datas inclusivas, zona de origem e hora local. Os demais filtros opcionais são `destination`, `vendor`, `payment`, `rate` e `weekday` (ISO de 1 a 7).

```python
from datetime import date
from services.demand import demand

data = demand(date(2026, 1, 1), date(2026, 10, 31), origin="132", hour=18)
```

## Etapa 3 — Interface planejada

Montar a página em inglês com Plotly, filtros aplicados em conjunto, navegação lateral, formatação americana e componentes reutilizáveis. Usar fundo `#0E1117`, cartões `#161B22`, destaque `#F5C518`, textos `#F0F3F6` e `#8B949E`, variações `#3FB950` e `#F85149`.

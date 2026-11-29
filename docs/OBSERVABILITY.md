# Observabilidade

O Credit Core expõe `/actuator/health` e, para o coletor interno, `/actuator/prometheus` via Micrometer. O Intelligence Service expõe `/health` e `/metrics` no formato Prometheus. Esses endpoints não devem ser publicados pela borda; no deploy, o coletor ADOT deve acessá-los dentro da task/rede privada e fazer remote write para AMP.

As APIs aceitam ou geram `X-Correlation-Id`, devolvem o mesmo valor ao cliente e o Java o insere no MDC durante a requisição. O Python cria spans API compatíveis com W3C `traceparent`; o runtime preserva o carrier recebido até que um exporter/collector seja configurado. A métrica Python usa somente o template da rota (por exemplo, `/health`), nunca identificadores de proposta, conteúdo de documento, renda, tokens ou dados pessoais como label.

Validação local:

```powershell
.\.venv\Scripts\python.exe scripts\harness.py lint
.\.venv\Scripts\python.exe scripts\harness.py quality
docker run --rm -v "${PWD}:/workspace" -w /workspace/backend-java maven:3.9.9-eclipse-temurin-21 mvn -q -Dtest=ProposalControllerRestTest test
```

## Estado AWS

As aplicações Java e Python estão implantadas em ECS. A primeira etapa do rollout criou o repositório ECR imutável do ADOT e atualizou a política OIDC restrita para publicar nele. AMP, AMG e as novas revisões ECS ainda aguardam o plano final e o rollout. Até essa aplicação, não há remote write nem traces distribuídos cloud comprovados. Não exponha `/metrics` ou `/actuator/prometheus` pela API Gateway.

O worker Python publica métricas Prometheus de processamento em `9464` (tipo de mensagem e resultado de baixa cardinalidade; sem IDs de proposta ou dados pessoais). O Java mantém `/actuator/prometheus` na porta interna 8080. A imagem Python busca e propaga `traceparent` nas mensagens SQS; o agente Java injeta o contexto no envio. Os endpoints permanecem privados à task/rede, e a captura de conteúdo de mensagens está desativada.

## Desenho de conclusão

1. Um ADOT Collector sidecar por task ECS faz scrape do Java em `localhost:8080/actuator/prometheus` e do worker Python em `localhost:9464/metrics`, a cada 60 segundos, e executa SigV4 remote write para AMP. O coletor usa a task role; adicionar apenas `aps:RemoteWrite` no workspace ARN.
2. AMP fornece o datasource gerenciado do AMG; um dashboard versionado mostra latência/erros HTTP, mensagens e duração do worker, JVM e filas/DLQ. Métricas de negócio nunca recebem IDs, CPF, renda ou conteúdo como labels.
3. ADOT recebe spans OTLP, remove atributos com URL/path, chave S3 e SQL antes da exportação e envia ao X-Ray com amostragem limitada. A propagação W3C por SQS usa somente `traceparent`/`tracestate` em atributos; um teste local verifica a ida e volta do contexto. Ainda falta confirmar um trace correlacionado na conta após o rollout.
4. As tasks Fargate são dimensionadas para aplicação + coletor. O Terraform registra as novas revisões, mas preserva o ownership dos serviços no fluxo de deploy (`ignore_changes`); após o apply, é necessário atualizar os serviços para as revisões instrumentadas e aguardar estabilização antes de validar AMP/X-Ray.
5. A role do AMG confia no serviço apenas para a conta e região desta implantação. As permissões de leitura X-Ray usam `*`, limitação da API IAM; por isso o acesso ao workspace fica somente com o usuário IAM Identity Center aprovado.

Limitações explícitas da PoC: o dashboard atual cobre latência/erros HTTP, processamento/duração do worker e heap JVM. Painéis de profundidade de filas/DLQs e latência/tokens Bedrock permanecem fora desta entrega; adicioná-los requer instrumentação e validação próprias, sem inferir tokens a partir de spans. Não há métricas de negócio com identificadores.

O ECR mantém as 25 imagens imutáveis mais recentes do coletor. Revisões ECS mais antigas podem continuar registradas, mas deixam de ser restauráveis quando a imagem referenciada expira; o rollback demonstrativo é limitado a essa janela.

## Estimativa e gate de custo (2026-11-29)

Premissas: coleta a cada 60 s, serviços ligados continuamente, 500–2.000 séries ativas no conjunto Java/Python e um Editor AMG. Isso não é medição de cardinalidade; AMP deve ser acompanhado depois da primeira ingestão.

| Componente | Estimativa mensal | Base |
|---|---:|---|
| AMP ingestão (21,6–86,4 milhões de amostras) | US$ 1,94–7,78 | US$ 0,90 por 10 milhões na primeira faixa; armazenamento e consultas podem acrescentar pouco, mas dependem do uso. Free Tier não assumido. |
| AMG, licença mínima de 1 Editor | US$ 9,00 | Cobrança por workspace/mês; a avaliação gratuita não foi considerada. |
| Fargate adicional para aumentar os dois tasks de 0,25 vCPU/0,5 GB para 0,5 vCPU/1 GB | cerca de US$ 18,02 | Diferença calculada com as tarifas de referência Linux/x86 de US$ 0,04048/vCPU-h e US$ 0,004445/GB-h, 730 h/mês. A tarifa regional final deve ser confirmada na calculadora AWS antes do apply. |
| X-Ray traces | variável; exemplo de aproximadamente US$ 0,24 para 148.800 traces/mês | AWS mostra 100 mil traces gravados grátis e exemplo de US$ 0,000005 por trace gravado; amostragem e taxa regional influenciam. |
| **Total contínuo indicativo** | **cerca de US$ 29–35/mês + X-Ray** | Exclui recursos existentes da PoC (NAT, RDS, API Gateway/ALB, tasks atuais, logs, Bedrock e dados de saída). Não é o custo total da conta. |

Para uma janela de coleta de 8 h/dia durante 30 dias, AMP cairia para aproximadamente 7,2–28,8 milhões de amostras (US$ 0,65–2,59); o acréscimo de Fargate seria aproximadamente US$ 0,20, mas a licença mínima AMG continua US$ 9 no mês. Desligar as tasks reduz Fargate e ingestão, mas não elimina a licença mensal do workspace AMG já usado.

**Aprovação registrada em 2026-11-29:** o operador aprovou até aproximadamente US$ 35/mês adicionais, mais X-Ray, para AMP/AMG e o aumento de capacidade das tasks. O provisionamento final está em andamento e ainda depende de um plano integral sem destruições. Essa estimativa contínua exclui a infraestrutura existente. Os preços podem variar por região, elegibilidade de Free Tier, volume de queries, cardinalidade, retenção, transferência e impostos.

Fontes oficiais: [AMP pricing](https://aws.amazon.com/prometheus/pricing/), [Managed Grafana pricing](https://aws.amazon.com/grafana/pricing/), [ADOT FAQ](https://aws.amazon.com/otel/faqs/), [Fargate pricing](https://aws.amazon.com/fargate/pricing/) e [CloudWatch/X-Ray pricing](https://aws.amazon.com/cloudwatch/pricing/). Para o fluxo técnico, ver [AMP com ADOT no ECS](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-onboard-ingest-metrics-OpenTelemetry-ECS.html).

Até o plano final e o rollout, a evidência fica limitada às métricas locais, ao exporter Python, aos builds dos containers e aos logs disponíveis no ECS; ainda não há amostras AMP, dashboards ou traces distribuídos cloud verificados.

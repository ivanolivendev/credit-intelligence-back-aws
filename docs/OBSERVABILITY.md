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

As aplicações Java e Python estão implantadas em ECS, mas AMP, AMG, ADOT ECS e um backend de traces ainda não foram provisionados. Portanto, não há dashboards, remote write ou traces distribuídos cloud comprovados. Não exponha `/metrics` ou `/actuator/prometheus` pela API Gateway.

O worker Python agora publica métricas Prometheus de processamento em `9464` (tipo de mensagem e resultado de baixa cardinalidade; sem IDs de proposta ou dados pessoais). O Terraform injeta essa porta como configuração da task; ainda falta implantar a imagem e o coletor ADOT sidecar. O Java mantém `/actuator/prometheus` na porta interna 8080. Ambos os endpoints permanecem privados à task/rede.

## Desenho de conclusão

1. Um ADOT Collector sidecar por task ECS faz scrape do Java em `localhost:8080/actuator/prometheus` e do worker Python em `localhost:9464/metrics`, a cada 60 segundos, e executa SigV4 remote write para AMP. O coletor usa a task role; adicionar apenas `aps:RemoteWrite` no workspace ARN.
2. AMP fornece o datasource gerenciado do AMG; um dashboard versionado mostra latência/erros HTTP, mensagens e duração do worker, JVM e filas/DLQ. Métricas de negócio nunca recebem IDs, CPF, renda ou conteúdo como labels.
3. ADOT recebe spans OTLP e exporta ao X-Ray com amostragem limitada. Completar propagação W3C por SQS usando message attributes e uma jornada sintética para verificar a mesma trace entre API, worker e Bedrock.
4. Dimensionar tasks Fargate para comportar aplicação + coletor e validar memória/CPU antes de habilitar o rollout. Criar AMP/AMG somente com opção Terraform desligada por padrão e plano revisado.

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

**Gate:** não criar AMP/AMG, aumentar tasks ou habilitar exportação de traces até o usuário confirmar o limite para esta observabilidade. O valor contínuo estimado já fica próximo ou acima do teto original de US$ 30/mês antes de considerar a infraestrutura existente. Os preços podem variar por região, elegibilidade de Free Tier, volume de queries, cardinalidade, retenção, transferência e impostos.

Fontes oficiais: [AMP pricing](https://aws.amazon.com/prometheus/pricing/), [Managed Grafana pricing](https://aws.amazon.com/grafana/pricing/), [ADOT FAQ](https://aws.amazon.com/otel/faqs/), [Fargate pricing](https://aws.amazon.com/fargate/pricing/) e [CloudWatch/X-Ray pricing](https://aws.amazon.com/cloudwatch/pricing/). Para o fluxo técnico, ver [AMP com ADOT no ECS](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-onboard-ingest-metrics-OpenTelemetry-ECS.html).

Até a aprovação do custo, a evidência fica limitada às métricas locais, ao exporter Python recém-adicionado e aos logs disponíveis no ECS; não há dashboards, remote write ou traces distribuídos cloud comprovados.

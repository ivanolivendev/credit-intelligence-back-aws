# Observabilidade

O Credit Core expõe `/actuator/health` e, para o coletor interno, `/actuator/prometheus` via Micrometer. O Intelligence Service expõe `/health` e `/metrics` no formato Prometheus. Esses endpoints não devem ser publicados pela borda; no deploy, o coletor ADOT deve acessá-los dentro da task/rede privada e fazer remote write para AMP.

As APIs aceitam ou geram `X-Correlation-Id`, devolvem o mesmo valor ao cliente e o Java o insere no MDC durante a requisição. A propagação entre mensagens usa W3C `traceparent` e `tracestate`. A métrica Python usa somente o template da rota (por exemplo, `/health`), nunca identificadores de proposta, conteúdo de documento, renda, tokens ou dados pessoais como label.

Validação local:

```powershell
.\.venv\Scripts\python.exe scripts\harness.py lint
.\.venv\Scripts\python.exe scripts\harness.py quality
docker run --rm -v "${PWD}:/workspace" -w /workspace/backend-java maven:3.9.9-eclipse-temurin-21 mvn -q -Dtest=ProposalControllerRestTest test
```

## Estado AWS

As aplicações Java e Python estão em ECS 1/1, task definitions Java `:7` e Python `:5`. AMP está `ACTIVE`; consulta PromQL autenticada retornou `up` para os jobs `credit-core` e `intelligence-worker`, e a métrica `intelligence_worker_messages_total` tem série com `outcome=success`. Health público retornou HTTP 200 e `/proposals` sem token retornou 401. Não exponha `/metrics` ou `/actuator/prometheus` pela API Gateway.

O worker Python publica métricas Prometheus de processamento em `9464` (tipo de mensagem e resultado de baixa cardinalidade; sem IDs de proposta ou dados pessoais). O Java mantém `/actuator/prometheus` na porta interna 8080. O worker preserva o contexto W3C nas mensagens SQS; o agente Java injeta o contexto no envio. O security matcher permite métricas Java somente por loopback e o ALB público responde 404 para `/actuator/prometheus` e `/metrics`. A captura de conteúdo de mensagens está desativada.

Uma requisição health amostrada apareceu no X-Ray. Após publicar a imagem Python `7f5245d` e atualizar ECS para a revisão `:6`, um replay sintético concluiu no DynamoDB e produziu uma trace X-Ray com 11 segmentos, incluindo `intelligence.worker.process` e chamadas a S3, SQS e DynamoDB; o resultado também atravessou o consumidor Java. Depois, uma requisição health Java real gerou um span `credit-core`; usando seu ID como pai W3C da mensagem SQS, o X-Ray retornou a trace `1-6b0cd590-b9a2e73ee1c148ffa11e6475` com 32 segmentos/subsegmentos, incluindo `intelligence.worker.process`, S3, SQS, DynamoDB e o consumidor Java. A correlação Java→Python está confirmada. A busca por `service("intelligence-worker")` pode não encontrar a span porque o X-Ray registra o nome da operação; valide pela trace e seus segmentos.

AWS Managed Grafana não faz parte do caminho de entrega desta conta demo: a conta não tem acesso à AWS Organizations e a consulta `grafana:ListWorkspaces` foi negada pela SCP `p-e8xj296d`. Não é necessário criar AMG para concluir a demonstração; o dashboard está disponível pela alternativa local descrita abaixo. O workspace AMG permanece uma opção futura caso a política da conta seja alterada.

### Grafana OSS local para a POC

Como o operador desta conta demo não tem acesso à AWS Organizations, o dashboard da POC pode ser aberto num Grafana OSS local, sem criar o workspace AMG bloqueado. O Grafana local consulta o AMP existente por SigV4; a identidade `grafana-local` usa `credential_process` para pedir credenciais temporárias renováveis ao AWS CLI. Nenhuma chave AWS é gravada no repositório. O servidor escuta somente em `127.0.0.1:3000`, com acesso anônimo de leitura, e provisiona uma cópia adaptada do dashboard versionado.

O health check do script exige a série `http_server_requests_seconds_count` do Java e informa se `intelligence_worker_messages_total` já existe ou se a consulta está indisponível. O worker só cria a série de mensagens após processar a primeira mensagem. O script não usa a métrica Prometheus `up`: os dois sidecars fazem scrapes cruzados de ambos os endpoints locais, então o AMP pode mostrar `up=0` mesmo quando as métricas válidas de cada serviço estão chegando.

No Windows, inicie, consulte o estado ou pare o serviço com:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 start
powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 status
powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 stop
```

Pré-requisitos: Windows PowerShell 5.1, AWS CLI v2 com sessão ativa no perfil `credit-demo`, Python 3 e permissão `aps:DescribeWorkspace` além das permissões AMP de consulta. Se a sessão expirar, renove-a com `aws login --profile credit-demo`.

O primeiro início baixa o Grafana OSS 13.3.2 do domínio oficial, valida o SHA-256 publicado pela Grafana, instala o plugin AMP assinado e prepara os arquivos locais em `%LOCALAPPDATA%`. O dashboard fica em `http://127.0.0.1:3000`. O Grafana escuta apenas em loopback, impõe o host `127.0.0.1`, desabilita autenticação básica e criação de conta administrativa inicial, e concede somente o papel Viewer anônimo. O perfil `credit-demo` é usado pelo processo local para consultas no endpoint fixo do workspace AMP; o cliente do dashboard não recebe as credenciais AWS.

Essa alternativa não cobra licença AMG nem exige acesso à Organizations. O AMP continua sujeito a cobranças por amostras ingeridas, armazenadas e consultadas; X-Ray e os recursos AWS já ativos também permanecem sujeitos ao uso. A tela local só fica acessível enquanto o processo estiver rodando neste computador. Fontes: [configurar Grafana OSS com AMP](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-onboard-query-standalone-grafana.html), [plugin AMP para Grafana](https://grafana.com/docs/plugins/grafana-amazonprometheus-datasource/latest/) e [preço do AMP](https://aws.amazon.com/prometheus/pricing/).

## Desenho de conclusão

1. Um ADOT Collector sidecar por task ECS faz scrape do Java em `localhost:8080/actuator/prometheus` e do worker Python em `localhost:9464/metrics`, a cada 60 segundos, e executa SigV4 remote write para AMP. O coletor usa a task role; adicionar apenas `aps:RemoteWrite` no workspace ARN.
2. AMP fornece o datasource Prometheus; o dashboard versionado pode ser visto no Grafana OSS local da POC. Um AMG continua sendo uma opção de hospedagem gerenciada se a política da Organizations for ajustada. O dashboard mostra latência/erros HTTP, mensagens e duração do worker e heap JVM; filas/DLQ permanecem fora do escopo. Métricas de negócio nunca recebem IDs, CPF, renda ou conteúdo como labels.
3. ADOT recebe spans OTLP, remove atributos com URL/path, chave S3 e SQL antes da exportação e envia ao X-Ray. Java usa amostragem de 1%; o worker Python usa `always_on` durante a PoC para diagnóstico. O custo de X-Ray varia com volume e deve ser observado. A propagação W3C por SQS usa somente `traceparent`/`tracestate` em atributos.
4. As tasks Fargate estão dimensionadas para aplicação + coletor. O Terraform registra as revisões, mas preserva o ownership dos serviços no fluxo de deploy (`ignore_changes`); o rollout atual foi feito explicitamente e está estável em 1/1.
5. As permissões de leitura X-Ray usam `*`, limitação da API IAM. AMG é opcional e não é requisito do fluxo local de demonstração.

Limitações explícitas da PoC: o dashboard atual cobre latência/erros HTTP, processamento/duração do worker e heap JVM. Painéis de profundidade de filas/DLQs e latência/tokens Bedrock permanecem fora desta entrega; adicioná-los requer instrumentação e validação próprias, sem inferir tokens a partir de spans. Não há métricas de negócio com identificadores.

O ECR mantém as 25 imagens imutáveis mais recentes do coletor. Revisões ECS mais antigas podem continuar registradas, mas deixam de ser restauráveis quando a imagem referenciada expira; o rollback demonstrativo é limitado a essa janela.

## Estimativa e gate de custo (2026-11-29)

Premissas: coleta a cada 60 s, serviços ligados continuamente e 500–2.000 séries ativas no conjunto Java/Python. Isso não é medição de cardinalidade; AMP deve ser acompanhado depois da primeira ingestão.

| Componente | Estimativa mensal | Base |
|---|---:|---|
| AMP ingestão (21,6–86,4 milhões de amostras) | US$ 1,94–7,78 | US$ 0,90 por 10 milhões na primeira faixa; armazenamento e consultas podem acrescentar pouco, mas dependem do uso. Free Tier não assumido. |
| Grafana OSS local | US$ 0 de serviço AWS | Executado no computador do operador; sem licença AMG ou workspace AMG. |
| Fargate adicional para aumentar os dois tasks de 0,25 vCPU/0,5 GB para 0,5 vCPU/1 GB | cerca de US$ 18,02 | Diferença calculada com as tarifas de referência Linux/x86 de US$ 0,04048/vCPU-h e US$ 0,004445/GB-h, 730 h/mês. A tarifa regional final deve ser confirmada na calculadora AWS antes do apply. |
| X-Ray traces | variável; exemplo de aproximadamente US$ 0,24 para 148.800 traces/mês | AWS mostra 100 mil traces gravados grátis e exemplo de US$ 0,000005 por trace gravado; amostragem e taxa regional influenciam. |
| **Total contínuo indicativo** | **cerca de US$ 20–26/mês + X-Ray** | AMP mais o incremento de Fargate; exclui recursos existentes da PoC (NAT, RDS, API Gateway/ALB, tasks atuais, logs, Bedrock e dados de saída). Não é o custo total da conta nem uma medição real. |

Para uma janela de coleta de 8 h/dia durante 30 dias, AMP cairia para aproximadamente 7,2–28,8 milhões de amostras (US$ 0,65–2,59). O Grafana local não adiciona licença AWS; para reduzir Fargate e ingestão fora da demonstração, é necessário parar as tasks de forma controlada.

### Cost Explorer: leitura atual (2026-11-29)

Consulta `GetCostAndUsage`, período `2026-11-01` a `2026-12-01`, agregação mensal por serviço, métricas `UnblendedCost` e `NetUnblendedCost`, perfil `credit-demo` na conta `526808519005`. O Cost Explorer retornou `Estimated=true`; os valores por serviço arredondam para US$ 0,00 nesta resposta. A listagem incluiu RDS, Glue, KMS, SNS, SQS, S3, Secrets Manager e transferência de dados, mas não incluiu Fargate/ECS, AMP ou X-Ray. Uma consulta diária retornou 30 buckets até 30/11, sem valores acima de US$ 0,000001 por serviço.

Isso é a leitura estimada atualmente disponibilizada pelo Cost Explorer, não uma fatura fechada nem confirmação de custo zero dos componentes omitidos. Os dados podem atrasar e os serviços sem linha não têm custo quantificável por esta consulta. Verifique novamente após a consolidação e confira a fatura/Billing antes de encerrar a janela AWS. AMG não foi criado e não deve ser incluído como custo desta POC.

**Aprovação registrada em 2026-11-29:** o operador aprovou até aproximadamente US$ 35/mês adicionais, mais X-Ray, para AMP e capacidade Fargate; depois autorizou usar Grafana OSS local como alternativa para a POC. AMP, ADOT e o aumento Fargate foram aplicados. AMG não foi criado e não é requisito de conclusão. A estimativa de US$ 20–26/mês para AMP e o incremento de Fargate é indicativa e exclui a infraestrutura existente; o Cost Explorer ainda não fornece custos estimados de Fargate, AMP ou X-Ray para esta conta/período. Os preços podem variar por região, elegibilidade de Free Tier, volume de queries, cardinalidade, retenção, transferência e impostos.

Fontes oficiais: [AMP pricing](https://aws.amazon.com/prometheus/pricing/), [Managed Grafana pricing](https://aws.amazon.com/grafana/pricing/), [ADOT FAQ](https://aws.amazon.com/otel/faqs/), [Fargate pricing](https://aws.amazon.com/fargate/pricing/) e [CloudWatch/X-Ray pricing](https://aws.amazon.com/cloudwatch/pricing/). Para o fluxo técnico, ver [AMP com ADOT no ECS](https://docs.aws.amazon.com/prometheus/latest/userguide/AMP-onboard-ingest-metrics-OpenTelemetry-ECS.html).

AMP e a coleta de métricas dos dois serviços foram verificadas na AWS. O dashboard versionado está provisionado no Grafana local e consultas SigV4 do Grafana retornam `credit-core` e `intelligence-worker`. O Grafana local é a rota acordada para a conta demo. A trace `1-6b0cd590-b9a2e73ee1c148ffa11e6475` confirma a correlação Java→Python e as chamadas S3/SQS/DynamoDB. O único fechamento cloud desta seção é obter a fatura consolidada: o Cost Explorer atual permanece estimado e omite Fargate, AMP e X-Ray.

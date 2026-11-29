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

Para completar esta etapa, provisionar a coleta privada com ADOT, configurar AMP e dashboard AMG somente após revisar o plano/custo, verificar amostras de ambas as aplicações e confirmar correlação de traces em uma jornada sintética. Até lá, a evidência limita-se às métricas e correlação locais e aos logs disponíveis no ECS.

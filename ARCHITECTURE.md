# Arquitetura do Credit Intelligence
## 1. Propósito e restrições
PoC backend para demonstrar engenharia de microsserviços, arquitetura AWS, testes, segurança, mensageria, observabilidade e entrega contínua em entrevista. Regras de negócio simples. Nada de frontend nessa fase; nada de Kubernetes, Kafka, autoscaling, microsserviço extra de birô, MFA obrigatório ou gate humano de deploy. Dados exclusivamente sintéticos. Não transformar a PoC em produto bancário.

## 2. Serviços
- **Credit Core**: Java 21, Spring Boot, arquitetura hexagonal, PostgreSQL no RDS, Flyway. Fonte de verdade do domínio: proposta, propriedade do analista, PDF associado, integração Consult Center v3 sandbox via `CreditBureauPort`, cálculo determinístico de renda/obrigações/capacidade, dossiê, decisão humana e auditoria básica. Java controla as transições; nenhum acesso Python ao PostgreSQL.
- **Intelligence Service**: Python/FastAPI; validação técnica do PDF, extração e normalização de um documento sintético consolidado; Bedrock para explicações/hipóteses sobre resultados calculados pelo Java. IA não calcula nem decide. DynamoDB para idempotência operacional e recuperação de resultados; TTL configurável, dimensionado para a janela de reentrega/redrive. A chave lógica inclui operação/revisão, não só proposta e tipo. Essa inclusão evita suprimir reprocessamentos legítimos; duração exata a calibrar.
- Ambos: imagens Docker, ECS Fargate, quantidade fixa de tasks por serviço, sem autoscaling. REST para operações imediatas; SQS para processamento assíncrono.

## 3. Jornada mínima
1. Analista autentica com email/senha Cognito; API valida JWT.
2. Envia uma proposta associada a um único PDF consolidado. S3 privado com URL pré-assinada. Para upload direto, Java emite URL, depois confirma existência, tamanho e propriedade da chave antes de aceitar processamento; detalhe do protocolo no contrato proposto.
3. Java grava proposta PENDING e solicitação de processamento no Outbox na mesma transação PostgreSQL. Retorna HTTP 202 com proposalId e endpoint de consulta. Relay publica no SQS.
4. Python consome, valida o PDF, extrai dados, controla operação no DynamoDB e publica resultado. Java consome resultado e persiste de forma idempotente.
5. Analista solicita consulta manual ao Consult Center v3 sandbox; Java registra resposta. Quando PDF e birô estiverem disponíveis, inicia análise financeira automaticamente. Se birô indisponível, sinaliza falha e permite nova tentativa (não inventa dados).
6. Java executa regras financeiras determinísticas e publica solicitação de explicação no SQS. Python chama Bedrock e devolve resultado. Falha persistente do Bedrock não invalida o cálculo: dossiê indica explicação indisponível.
7. Proposta aparece como COMPLETED quando dossiê está pronto. Analista consulta e decide APPROVED ou REJECTED. Até então decisão ausente. Arquivamento administrativo por atributo, sem exclusão física, com justificativa e responsável.
8. Consulta REST (polling) permite ver mudanças; sem WebSockets. Falhas operacionais são campos/indicadores separados, não máquina de estados complexa.

PDF com identidade sintética, renda mensal, despesas, descontos/obrigações e dados do crédito solicitado; fixar template e exemplos antes do primeiro teste. Valores monetários decimais; Java aplica as regras. Fórmulas mínimas devem ser explicitadas antes da implementação; não inventar política bancária real.

## 4. Comunicação e consistência
```mermaid
flowchart LR
 A[Analista/API] --> G[API Gateway HTTPS]
 G --> J[Credit Core Java]
 J --> R[(RDS PostgreSQL + Outbox)]
 J --> S[(S3 privado)]
 J --> B[Consult Center sandbox]
 R --> O[Relay Outbox]
 O --> Q1[SQS requests]
 Q1 --> P[Intelligence Python]
 P --> S
 P --> D[(DynamoDB)]
 P --> AI[Amazon Bedrock]
 P --> Q2[SQS results]
 Q2 --> J
 Q1 -. falhas .-> DL1[DLQ requests]
 Q2 -. falhas .-> DL2[DLQ results]
```
Duas filas principais e duas DLQs. Envelope JSON com schemaVersion, messageId, proposalId, operationId, type, payload, correlação. Requests: EXTRACTION_REQUESTED e AI_ANALYSIS_REQUESTED; results: EXTRACTION_RESULT e AI_ANALYSIS_RESULT. Nomes são proposta de contrato, não decisão adicional já aprovada. Referências S3, jamais PDF na mensagem. IDs estáveis por operação/revisão; entrega pelo menos uma vez, não prometer exactly-once. Outbox com reenvio e controle de concorrência; Java deduplica resultados na transação de persistência. Python usa escrita condicional para impedir execução concorrente, guarda resultado antes de confirmar mensagem e reusa ao receber duplicata; falha entre chamada Bedrock e registro pode gerar nova chamada. Retry com backoff, timeout e DLQ; erros permanentes de documento podem retornar imediatamente resultado de falha. Definir visibility timeout maior que processamento ou renovar; configurar redrive/testes. Correlacionar traces distribuídos por carriers compatíveis com OpenTelemetry.

## 5. Segurança
- Cognito/JWT sem MFA obrigatório; analista só acessa propostas próprias, admin lista geral e arquiva, sem assumir automaticamente função de aprovação. Spring Security valida token, emissor, destinatário e grupos/escopos.
- IAM roles independentes de Java/Python com menor privilégio; task execution role separada para pull/logs/injeção de segredos. Secrets Manager para banco e API do birô; local via variáveis sem segredos no Git.
- HTTPS no endpoint padrão API Gateway; domínio próprio dispensável. Criptografia em trânsito e repouso, S3 privado com links assinados de curta validade. Rate limiting, limites de PDF, validação de propriedade e autorização em backend. Python valida tipo/conteúdo real e parse; Java valida permissões, limites e regras.
- Logs sem CPF completo, PDF, valores sensíveis, tokens ou credenciais. Auditoria simples com responsável, timestamps, operações e decisão. Evitar expor /actuator/prometheus ou /metrics publicamente.

## 6. Infraestrutura e operação
Terraform: VPC com sub-redes privadas para apps e RDS, Security Groups, API Gateway com integração privada compatível (detalhe de VPC Link/ALB ou alternativa a definir), conectividade de saída do Java para Consult Center e AWS (NAT e/ou endpoints conforme necessidade e custo), Cognito, RDS backups, S3, SQS, DynamoDB, ECR, ECS Fargate, Secrets Manager, IAM, observabilidade. Sem multi-região. Provisionamento inicial separado do deploy de aplicações, nunca destruir recursos por padrão. Região, CIDR, sizing, modelo Bedrock e limites de custo pendentes de validação da conta/credito. Não supor gratuidade permanente.

## 7. Observabilidade
Java: Micrometer + Actuator, métricas JVM, HTTP, banco, negócio; Python: Prometheus client e métricas de extração/IA. Amazon Managed Service for Prometheus e Amazon Managed Grafana, coletor ADOT no ECS para scrape/remote write; CloudWatch logs estruturados e recursos AWS. OpenTelemetry desde o início para tracing Java/SQS/Python/Bedrock; backend de traces AWS a configurar, sem presumir necessidade de ferramenta extra. Dashboards mínimos: latência/erros API, jobs e falhas, filas/DLQ, latência/tokens Bedrock, recursos. Correlate por traceId/operationId; nunca usar CPF como label.

## 8. DevOps e qualidade
Monorepo GitHub; uma branch por tarefa, PR e main protegida, pipelines independentes por alterações. CI GitHub Actions: testes, contratos, lint, quality gates. Merge main gera imagens versionadas (preferir SHA imutável), ECR, rolling update ECS automático sem gate humano de deploy; smoke tests e rollback verificável. GitHub OIDC sem chaves permanentes; separar permissões de app deploy/infra. Flyway com migrações compatíveis; documentar rollback de banco (rollback de imagem não desfaz migração).
JUnit/Mockito, JaCoCo, PIT; pytest/Coverage.py; Testcontainers PostgreSQL, LocalStack quando compatível, testes AWS reais para lacunas; ArchUnit, Checkstyle, Ruff; REST Assured para E2E via API; contratos REST/SQS; carga e falhas básicas. Quality gates iniciais: linhas 70%, branches 60%, mutação Java 65% (job separado), complexidade por método máx 15, testes 100% aprovados, zero violações de arquitetura e lint. Priorizar casos críticos de autorização, cálculo, idempotência, falhas. Não perseguir 100% de cobertura.

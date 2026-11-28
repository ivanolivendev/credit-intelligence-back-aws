# Registro de decisões
Data-base: 27/11/2026. Não alterar decisões aprovadas sem solicitação explícita.

| ID | Decisão | Estado |
|---|---|---|
| D01 | Backend only; PoC para entrevista, funcionalidades mínimas | Aprovada |
| D02 | Dois serviços Java/Python; birô interno ao Java via porta/adaptador | Aprovada |
| D03 | PostgreSQL/RDS, S3, DynamoDB operacional do Python | Aprovada |
| D04 | REST + duas filas SQS e DLQs; Outbox Java; retry/idempotência | Aprovada |
| D05 | Cognito/JWT sem MFA obrigatório; RBAC admin/analista; analista só próprios dados; arquivamento | Aprovada |
| D06 | IAM roles, Secrets Manager, HTTPS e criptografia, rate limits, PDF validado, logs protegidos | Aprovada |
| D07 | VPC privada, ECS Fargate, RDS backups; fixo por serviço, sem autoscaling nem multi-região | Aprovada |
| D08 | Micrometer/Actuator, Python metrics, AMP/AMG, CloudWatch e OpenTelemetry | Aprovada |
| D09 | GitHub monorepo, Issues, branch/PR, Actions, ECR, rolling deploy sem aprovação humana, OIDC, Terraform | Aprovada |
| D10 | TDD seletivo, PoC referência, vertical slice cedo, local+AWS | Aprovada |
| D11 | Testcontainers, LocalStack, contratos, ArchUnit/Checkstyle/Ruff, E2E API, carga/resiliência básica | Aprovada |
| D12 | Gates: linhas 70%, branches 60%, mutação 65%, complexidade por método 15, testes/lint/arquitetura | Aprovada |
| D13 | PDF único consolidado; envio dispara processamento, 202; PENDING/COMPLETED, decisão APPROVED/REJECTED separada | Aprovada |
| D14 | Consulta manual ao Consult Center v3 sandbox; análise inicia após dados necessários, IA complementar | Aprovada |
| D15 | OpenAPI/Swagger e JSON Schema; auditoria e falhas mínimas | Aprovada |
| D16 | Sete skills, roteamento modelos, contexto seletivo, diagnóstico e recuperação; sem skill de monitoramento de saldo/token | Aprovada |
| D17 | Harness: TDD, evidências, docs, checkpoints, inner/outer loop e integração GitHub | Aprovada |
| P01 | Endpoints exatos e protocolo de upload direto, nomes e schema das mensagens | Proposta de implementação |
| P02 | Região/sizing, rede/egress, parâmetros concretos retry/TTL, backend traces | Definir mediante conta e teste |
| P03 | Template PDF sintético e fórmula financeira mínima | Definir antes de codificar |
| P04 | Modelos concretos do Codex por agente, compatibilidade da instalação, comandos scripts | Verificar no repositório |
| P05 | Comprovar sandbox Consult Center com documentos de teste e sem cobrança | Pendente |

Nenhum deploy, build, teste ou integração real foi executado por este pacote. Não confundir projeto planejado com estado implementado.

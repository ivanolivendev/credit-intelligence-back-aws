# Harness Engineering — desenho v1

Sete skills ativas em `.codex/skills/`, com agentes nativos em `.codex/agents/`:
1. Java Backend: Spring Boot, domínio, ports/adapters, JPA, Flyway, Outbox e autorização.
2. Python Intelligence: FastAPI, PDF, SQS, DynamoDB, Bedrock, métricas e contratos.
3. AWS & DevOps: Terraform, containers, IAM/OIDC, CI/CD e validação AWS.
4. TDD & QA: Red/Green/Refactor, contratos, testes e evidências.
5. Model Routing: seleção por risco/complexidade, escalonamento; modelos concretos após verificação na instalação. Configuração nativa de agentes `.codex/agents/*.toml`, sem orquestrador externo.
6. Context Management: instruções hierárquicas, busca localizada, compactação de logs, handoff; sem RAG, sem banco vetorial.
7. Diagnostic & Recovery: reprodução, evidência, causa raiz, diff mínimo, revalidação e escalonamento/timeboxing.

Não criar oitava skill de monitoramento do saldo de tokens (explicitamente descartada).
## Comandos-alvo (a implementar e testar)
- bootstrap: preparar dependências locais
- up/down: Docker Compose e LocalStack
- unit: unitários rápidos
- integration: PostgreSQL/serviços locais
- contracts: validar schemas/compatibilidade
- lint: Checkstyle/Ruff e arquitetura
- quality: cobertura/complexidade/ArchUnit
- mutation: PIT em job separado
- e2e: jornada API local Java → SQS → Python → SQS → Java
- smoke-aws: validação pós-deploy com dados sintéticos
- infra-plan: Terraform fmt/init/validate offline; o plano autenticado e apply permanecem separados e autorizados
Usar scripts do repositório como única interface e reutilizá-los no CI. A interface reproduzível é `scripts/harness.py`: no Windows, execute `.venv\Scripts\python.exe scripts/harness.py <comando>`; em Linux/macOS, `scripts/harness.sh <comando>`. `integration` inicia o LocalStack por Docker e usa a `.venv` local; `unit` executa testes Python e testes Java `*Test` sem depender de Testcontainers. O gate CI Java também executa as classes `*IT` em runner com Docker socket. O teste E2E aceita `LOCALSTACK_HOST_PORT`, `POSTGRES_HOST_PORT` e `JOURNEY_HOST_PORT` para escolher portas locais quando as padrão já estiverem ocupadas. Os comandos que requerem Docker, Terraform ou AWS falham claramente se a ferramenta não estiver presente.

`smoke-aws` é somente leitura. Configure `AWS_SMOKE_URL` com a URL HTTPS do API Gateway e credenciais AWS ativas para a conta aprovada. O comando fixa a região `us-east-2` e a conta `526808519005`, verifica que os dois serviços ECS estão na capacidade desejada, que `/actuator/health` retorna `UP`, `/proposals` sem JWT retorna `401` e `/actuator/prometheus` permanece protegido e retorna `401`. Não cria propostas nem imprime credenciais ou payloads.

## Guardrails
Critério de pronto: comportamento aceito, testes executados, gates atendidos, contratos/documentos atualizados quando necessário, PR com evidências, nenhum segredo e escopo intacto. Risco alto exige revisão mais profunda; baixo risco exige apenas validações pertinentes. Limitar reiterações e impedir correções especulativas; não reexecutar tudo por hábito. Não armazenar logs integrais sensíveis no contexto. Não criar duplicação de fonte de verdade entre Markdown e GitHub Issues: backlog é mapa de dependências, Issues são execução, PROGRESS é checkpoint.

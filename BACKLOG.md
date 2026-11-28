# Backlog de entrega incremental
Status inicial: planejado. Criar Issues no GitHub a partir dos itens abaixo quando houver repositório autorizado. Não rodar etapas em paralelo quando houver dependências. Execute todos os itens de forma autônoma conforme RUN_PROJECT.md; avançar ao próximo item assim que os critérios forem atendidos. Se uma dependência externa bloquear um item, executar todos os demais itens independentes e registrar o impedimento.
| ID | Incremento | Critério verificável |
|---|---|---|
| B01 | Inventário da PoC e bootstrap do monorepo/harness | baseline anterior preservada se disponível; ausência da PoC não bloqueia; decisão de reuso por componente; árvore e comandos de validação; versões compatíveis; nenhuma infraestrutura criada |
| B02 | Contratos e dados sintéticos | template PDF, regras mínimas, OpenAPI e schemas de mensagem validados; fixture sintética |
| B03 | Primeira jornada local — envio e extração | Java cria proposta PENDING e Outbox, PDF no S3 local, SQS request, Python extrai, Dynamo registra, resultado retorna ao Java; Testcontainers e LocalStack ou substituto compatível |
| B04 | Primeira jornada vertical ponta a ponta | Consulta sandbox/fixture controlada, análise determinística, Bedrock mock local, dossiê, COMPLETED, decisão humana, falhas básicas; REST Assured |
| B05 | Infra AWS e primeiro deploy antecipado | Terraform plan revisado; após autorização, ECS/ECR/RDS/S3/SQS/Dynamo/Cognito e rede funcionais, GitHub OIDC e smoke test do fluxo vertical; infraestrutura dimensionada para PoC |
| B06 | Integrações reais de demonstração | Consult Center sandbox e Bedrock usando dados sintéticos; testes reais aprovados, resiliência e dedupe |
| B07 | Segurança e observabilidade completas | RBAC testado, acesso segregado, secrets, criptografia, logs, AMP/AMG, métricas Java/Python e traces correlacionados |
| B08 | Pipeline de entrega e qualidade | CI/quality gates operacionais, imagens SHA, rolling update e rollback de app exercitado, smoke tests e relatórios de qualidade |
| B09 | Ensaio de entrevista | jornada demonstrável AWS, diagramas/documentação, evidência dos testes e explicação de trade-offs; plano de custos/limpeza |

B01–B04: inner loop. B05: outer loop cedo; depois evoluir local e AWS por incrementos. Segurança básica, CI rápido, instrumentação inicial e testes devem começar junto com o primeiro código, mesmo que sua validação completa aconteça em B07–B08. Não esperar até o fim.

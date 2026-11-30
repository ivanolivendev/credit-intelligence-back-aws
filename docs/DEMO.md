# Roteiro de demonstração

## Estado da validação AWS

| Parte | Evidência atual | Como apresentar |
|---|---|---|
| Base e API | Conta `526808519005`, região `us-east-2`; RDS disponível; serviços ECS Java/Python 1/1; API Gateway responde health `UP`. | Jornada cloud implantada; não exibir credenciais nem dados de clientes. |
| Cognito e Credit Core | Access token Cognito do usuário sintético `analyst` foi aceito; `POST /proposals` retornou `201` e criou uma proposta `DRAFT` sintética. | Demonstra autenticação e gravação. Não há endpoint GET de listagem implementado. |
| Consult Center | Adapter v3 sandbox está no ECS Java; rota autenticada de proposta sintética retornou HTTP 202, `AVAILABLE` e referência segura `consult-center-4042`. Em 29/11/2026, os três documentos públicos de homologação foram consultados diretamente: cenário completo HTTP 200; limpo HTTP 200; indisponível HTTP 502 `fornecedor_indisponivel`. | Os cenários completo e limpo são consultas bem-sucedidas; “limpo” significa sem restrições, não falha. A indisponibilidade é o único erro esperado e a API Java traduz falha upstream para HTTP 503. Agora o analista fornece o CPF no corpo JSON de cada chamada; o Credit Core encaminha qualquer valor preenchido, sem allowlist de cenário, e persiste apenas status/referência, sem salvar CPF ou resposta bruta. O token publicado pela documentação é a credencial pública do sandbox, não credencial de produção. |
| Bedrock | Em 2026-11-29, a jornada AWS autenticada concluiu a extração sintética e gravou `AI_ANALYSIS_RESULT/SUCCESS` na tabela DynamoDB. As filas de requests/results e DLQs ficaram vazias; ECS Java/Python estavam 1/1 e não houve erros Java recentes. | A inferência real, o armazenamento do resultado pelo worker e o consumo da fila pelo Java estão comprovados. Não afirmar leitura direta do dossiê no PostgreSQL: a API não expõe endpoint GET para isso. |
| Qualidade e rollback | CI remoto aprovou contratos, Python, Java/Testcontainers, imagens, Terraform, E2E, mutation e qualidade Java. Rollback ECS manual foi exercitado: task definition idêntica de teste revision 6 e retorno à revision 4. Role OIDC foi aplicada e verificada por trust policy em 29/11/2026. | O serviço voltou a 1/1; health `200`, rota protegida sem token `401`, rollout `COMPLETED` e target saudável. Deploy OIDC pela `main` e rollback automático do workflow ainda aguardam as variáveis do repositório e a PR única ao final. |
| Observabilidade cloud | AMP/ADOT estão implantados; métricas Java/Python e Grafana OSS local estão verificados. X-Ray confirmou uma trace iniciada por span Java real, com o worker Python, S3, SQS, DynamoDB e o consumidor Java correlacionados. | Correlação Java→Python comprovada. Cost Explorer segue estimado e omite Fargate, AMP e X-Ray; custo faturado final pendente de consolidação, conforme `OBSERVABILITY.md`. |

## Pré-voo AWS

1. Rode `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 smoke-aws` com `AWS_SMOKE_URL` apontando para o API Gateway. O smoke somente lê identidade/ECS e consulta health/rota protegida; o resultado comprovado foi conta `526808519005`, região `us-east-2`, serviços ECS estáveis, health `UP` e `/proposals` sem JWT retornando `401`.
2. Confirme a identidade e região com `aws sts get-caller-identity --profile credit-demo` e `aws configure get region --profile credit-demo`.
3. Confirme o RDS `available` e a API Gateway antes de abrir a demo.
4. Com usuário sintético Cognito `analyst`, valide apenas operações de demonstração autorizadas.
5. Use somente os valores e fixtures sintéticos documentados. Não registre JWT, payload de documento, CPF ou saída bruta do bureau.
6. Bedrock pode ser demonstrado com a evidência da jornada autenticada de 2026-11-29: operação `AI_ANALYSIS_RESULT/SUCCESS` no DynamoDB e fila de resultados drenada. Não exiba o texto de explicação nem alegue leitura direta do dossiê no PostgreSQL.
7. Ao final, encerre a janela de demo seguindo o plano de limpeza revisado em `AWS_DEPLOYMENT.md`; não desative proteção do RDS nem destrua recursos automaticamente.

## Jornada local comprovada

1. Apresente `ARCHITECTURE.md`: Credit Core mantém domínio e decisão humana; Intelligence Service apenas extrai e explica dados já calculados.
2. Rode `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 e2e`. A jornada cria proposta/Outbox no Java, atravessa SQS, Python, DynamoDB, SQS e retorna a proposta como `COMPLETED`.
3. Mostre que a chave de operação/revisão garante deduplicação e que Java é o único escritor do PostgreSQL.
4. Mostre a regra financeira com `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 mutation`: capacidade, DTI e ausência de decisão automática. A decisão final continua humana.
5. Mostre `/actuator/prometheus` e `/metrics` apenas na rede interna e o `X-Correlation-Id`; não apresentar documento, valores financeiros, token ou dado pessoal em log/label.

## Evidências repetíveis

- `harness.ps1 contracts`: contrato REST/SQS e fixture sintética.
- `harness.ps1 quality`: testes Python e cobertura mínima.
- `harness.ps1 infra-plan`: fmt/init/validate offline dos módulos Terraform.
- CI: contratos, Python, Java/Testcontainers, imagens, Terraform, E2E, mutação e qualidade Java.

## Limites que devem ser ditos na entrevista

LocalStack e o mock de Bedrock não são AWS/Bedrock reais. A base AWS, API, Cognito, Consult Center sandbox, jornada Bedrock AWS, AMP/ADOT, Grafana OSS local e rollback ECS manual estão comprovados conforme a tabela. O operador confirmou que o dashboard Grafana local abriu corretamente em 2026-11-29. A role OIDC existe, mas o deploy federado e o rollback automático do workflow ainda não foram exercitados. Nunca demonstrar esses itens como concluídos antes da evidência indicada.

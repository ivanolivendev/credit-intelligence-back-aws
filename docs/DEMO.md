# Roteiro de demonstração

**Estado do código e do deploy:** esta tabela registra evidências do último deploy AWS. As novas rotas de upload S3, listagem/detalhe/polling, persistência de dados extraídos, CORS browser e Hosted UI PKCE estão implementadas na branch de hardening, mas ainda aguardam CI, merge e deploy; não devem ser apresentadas como já ativas no endpoint AWS.

## Estado da validação AWS

| Parte | Evidência atual | Como apresentar |
|---|---|---|
| Base e API | Conta `526808519005`, região `us-east-2`; RDS disponível; serviços ECS Java/Python 1/1; API Gateway responde health `UP`. | Jornada cloud implantada; não exibir credenciais nem dados de clientes. |
| Cognito e Credit Core | Access token Cognito do usuário sintético `analyst` foi aceito; `POST /proposals` retornou `201` e criou uma proposta `DRAFT` sintética. | Demonstra autenticação e gravação. Não há endpoint GET de listagem implementado. |
| Consult Center | Adapter v3 sandbox está no ECS Java. As três fixtures foram chamadas diretamente no sandbox: completo HTTP 200; limpo HTTP 200; indisponível HTTP 502 `fornecedor_indisponivel`. A rota autenticada já retornou HTTP 202/`AVAILABLE` para fixture sintética. | O script `scripts/bureau-smoke.ps1` valida os três resultados pela API publicada, usando a proposta sintética existente. O Credit Core encaminha o CPF recebido sem allowlist e persiste só status/referência. O teste autenticado dos três casos na API implantada ainda está pendente. |
| Bedrock | Em 2026-11-29, a jornada AWS autenticada concluiu a extração sintética e gravou `AI_ANALYSIS_RESULT/SUCCESS` na tabela DynamoDB. As filas de requests/results e DLQs ficaram vazias; ECS Java/Python estavam 1/1 e não houve erros Java recentes. | A inferência real, o armazenamento do resultado pelo worker e o consumo da fila pelo Java estão comprovados. Não afirmar leitura direta do dossiê no PostgreSQL: a API não expõe endpoint GET para isso. |
| Qualidade e rollback | CI passou nos oito gates; o deploy OIDC da `main` concluiu com sucesso no workflow `46350625699`. Uma tentativa anterior falhou no smoke e o rollback automático do workflow foi observado. | ECS está estável em 1/1 (Java task `:9`, Python `:8`); health `200`; rotas protegidas sem token `401`. |
| Observabilidade cloud | AMP/ADOT estão implantados; métricas Java/Python e Grafana OSS local estão verificados. X-Ray confirmou uma trace iniciada por span Java real, com o worker Python, S3, SQS, DynamoDB e o consumidor Java correlacionados. | Correlação Java→Python comprovada. Cost Explorer segue estimado e omite Fargate, AMP e X-Ray; custo faturado final pendente de consolidação, conforme `OBSERVABILITY.md`. |

## Pré-voo AWS

1. Rode `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 smoke-aws` com `AWS_SMOKE_URL` apontando para o API Gateway. O smoke somente lê identidade/ECS e consulta health/rota protegida; o resultado comprovado foi conta `526808519005`, região `us-east-2`, serviços ECS estáveis, health `UP` e `/proposals` sem JWT retornando `401`.
2. Confirme a identidade e região com `aws sts get-caller-identity --profile credit-demo` e `aws configure get region --profile credit-demo`.
3. Confirme o RDS `available` e a API Gateway antes de abrir a demo.
4. Com usuário sintético Cognito `analyst`, valide apenas operações de demonstração autorizadas.
5. Use somente os valores e fixtures sintéticos documentados. Para validar a integração do birô publicada, execute `powershell -ExecutionPolicy Bypass -File scripts/bureau-smoke.ps1 -PasswordFile .\analyst-password.txt`; alternativamente, omita o argumento e informe a senha no prompt seguro. O arquivo local é ignorado pelo Git. O script usa a proposta sintética existente e imprime somente o rótulo do cenário e o status HTTP. Não registre JWT, senha, CPF ou saída bruta do bureau.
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

LocalStack e o mock de Bedrock não são AWS/Bedrock reais. A base AWS, API, Cognito, Consult Center sandbox, jornada Bedrock AWS, AMP/ADOT e Grafana OSS local estão comprovados conforme a tabela. O deploy federado da `main` concluiu pelo workflow `46350625699`; uma tentativa anterior comprovou o rollback automático. O smoke autenticado dos três cenários do birô pela API implantada e a fatura AWS consolidada ainda estão pendentes.

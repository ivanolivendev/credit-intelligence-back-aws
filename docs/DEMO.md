# Roteiro de demonstração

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

LocalStack e o mock de Bedrock não são AWS/Bedrock reais. Consult Center, Bedrock, AMP/AMG/ADOT, smoke AWS e rollback de ECS exigem a janela AWS autorizada, dados sintéticos e as credenciais/sandbox correspondentes. Nunca demonstrar esses itens como concluídos antes dessa execução.

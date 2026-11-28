# Deploy AWS da PoC

## Limite atual

O alvo confirmado é a conta de projeto `526808519005`, região `us-east-2`. A conta `174364623657` é gerencial e não é alvo de deploy. A identidade efetiva deve ser conferida antes de qualquer `apply` com `aws sts get-caller-identity --profile credit-demo`.

`credit-intelligence-ecs-task-role` existente com `AdministratorAccess` não deve ser usada pelo deploy. O Terraform define roles novas, assumidas exclusivamente por `ecs-tasks.amazonaws.com`:

- `credit-intelligence-ecs-task-execution`: somente a política gerenciada de execução ECS;
- `credit-intelligence-ecs-java-task`: S3 do prefixo de propostas e as filas necessárias ao Java;
- `credit-intelligence-ecs-python-task`: leitura S3, consumo/publicação SQS e operações condicionais da tabela DynamoDB.

Bedrock não recebe autorização nesta etapa. Sua policy só deve ser acrescentada após escolher um modelo, verificar disponibilidade na região e aprovar o uso de B06.

## Sequência segura

1. No console, confirme que o ID da conta é `526808519005` e que a região é `us-east-2`.
2. Configure uma identidade CLI de curta duração para essa mesma conta; não crie access keys permanentes para a automação.
3. Copie `infra/terraform.tfvars.example` para um arquivo ignorado `terraform.tfvars`; mantenha `rds_deletion_protection = true`.
4. Execute `terraform -chdir=infra plan -var-file=terraform.tfvars -out=tfplan` e revise a conta, recursos e eventuais replaces/destroys antes de aplicar.
5. Aplique apenas o plano revisado. Nenhum service ECS é iniciado por este módulo: imagens imutáveis, configuração de produção, health endpoint e CI/OIDC são pré-requisitos do deploy de aplicações.
6. Após o deploy de imagens, valide API, RDS, SQS/DLQ e logs usando somente PDF e identidades sintéticas.

## Meta de custo de US$30/mês

Não é uma cotação nem teto garantido. A configuração padrão agora deixa `enable_nat_gateway = false` e `enable_api_edge = false`. Assim, o plano-base cria somente a fundação sem recursos de custo horário de rede/borda: RDS pequeno privado, armazenamento, filas, DynamoDB sob demanda, ECR, Cognito, cluster ECS vazio e IAM. Para baixo volume, a ordem de grandeza é US$14–20/mês: RDS pequeno e armazenamento dominam; S3, SQS, DynamoDB, Cognito e ECR dependem de uso.

Uma jornada sempre ligada não cabe em US$30/mês dentro da arquitetura aprovada. Premissas de referência: duas tasks Fargate de 0,25 vCPU/0,5 GiB por 730h custam cerca de US$18; NAT em Ohio custa US$0,045/h mais US$0,045/GB (cerca de US$33 antes de dados); ALB e VPC Link adicionam custos horários. RDS, borda, logs, tráfego e Bedrock vêm além disso. A opção compatível para uma demonstração é habilitar borda e egress somente em uma janela curta e aprovada, sabendo que o Terraform não deve destruir recursos existentes automaticamente.

Para manter a meta, não habilite `enable_nat_gateway` nem `enable_api_edge` sem uma estimativa revisada. Faça uma estimativa no AWS Pricing Calculator e configure Budget/alertas antes do apply. Bedrock, AMP/AMG e Consult Center permanecem fora do plano-base.

Referências: [NAT Gateway](https://aws.amazon.com/vpc/pricing/), [Fargate](https://aws.amazon.com/fargate/pricing/), [RDS PostgreSQL](https://aws.amazon.com/rds/postgresql/pricing/), [Bedrock](https://aws.amazon.com/bedrock/pricing/).

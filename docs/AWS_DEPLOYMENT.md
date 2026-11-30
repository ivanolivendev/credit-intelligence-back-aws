# Deploy AWS da PoC

## Limite atual

O alvo confirmado é a conta de projeto `526808519005`, região `us-east-2`. A conta `174364623657` é gerencial e não é alvo de deploy. A identidade efetiva deve ser conferida antes de qualquer `apply` com `aws sts get-caller-identity --profile credit-demo`.

`credit-intelligence-ecs-task-role` existente com `AdministratorAccess` não deve ser usada pelo deploy. O Terraform define roles novas, assumidas exclusivamente por `ecs-tasks.amazonaws.com`:

- `credit-intelligence-ecs-task-execution`: somente a política gerenciada de execução ECS;
- `credit-intelligence-ecs-java-task`: S3 do prefixo de propostas e as filas necessárias ao Java;
- `credit-intelligence-ecs-python-task`: leitura S3, consumo/publicação SQS e operações condicionais da tabela DynamoDB.

O B06 usa somente o perfil Geo `us.amazon.nova-micro-v1:0`, confirmado ativo em `us-east-2`. A inferência pode ser roteada dentro dos EUA (`us-east-1`, `us-east-2`, `us-west-2`) e é cobrada por tokens. Quando `bedrock_model_arn` estiver configurado, a task Python recebe `bedrock:InvokeModel` somente para esse perfil e os três ARNs do modelo, condicionados ao perfil. O payload contém apenas capacidade e razão dívida/renda sintéticas; a IA não calcula nem decide.

## Sequência segura

1. No console, confirme que o ID da conta é `526808519005` e que a região é `us-east-2`.
2. Configure uma identidade CLI de curta duração para essa mesma conta; não crie access keys permanentes para a automação.
3. Copie `infra/terraform.tfvars.example` para um arquivo ignorado `terraform.tfvars`; mantenha `rds_deletion_protection = true`.
4. Execute `terraform -chdir=infra plan -var-file=terraform.tfvars -out=tfplan` e revise a conta, recursos e eventuais replaces/destroys antes de aplicar.
5. Antes do primeiro serviço, faça o bootstrap de state em `infra/state`, crie `backend.hcl` ignorado a partir do exemplo e migre o state para o bucket criptografado/versionado. O bootstrap e a migração também exigem revisão de plano.
6. Publique as duas imagens com digest ECR imutável, escolha e aprove um caminho de egress, e então habilite `deploy_services`, os dois digests e somente os flags necessários no `terraform.tfvars` ignorado. A configuração falha se uma imagem não estiver fixada por digest ou se não houver NAT/endpoints privados.
7. O provider OIDC e a role `arn:aws:iam::526808519005:role/credit-intelligence-github-deploy` já foram aplicados e verificados na conta-alvo. Em Settings → Secrets and variables → Actions → Variables, configure `AWS_DEPLOY_ROLE_ARN` com esse ARN e `AWS_SMOKE_URL` com `https://u0wm6bal2a.execute-api.us-east-2.amazonaws.com`. A trust policy usa o `sub` OIDC imutável, preso aos IDs do owner/repositório e à branch `main`. Após a PR única ser mesclada, o workflow registra os dois task definitions anteriores, valida `/actuator/health` e a rota protegida (`401` sem JWT), e repete essas validações após rollback. Não use access keys permanentes nem a role manual com `AdministratorAccess`.
   O GitHub Actions é o dono das revisões posteriores das task definitions; Terraform cria a revisão inicial, mas ignora a alteração de `task_definition` nos services para não desfazer um rollout aprovado pelo CI.
8. Após o deploy, valide API, RDS, SQS/DLQ e logs usando somente PDF e identidades sintéticas; só então mantenha a janela de demonstração pelo tempo necessário.

## Meta de custo de US$30/mês

Não é uma cotação nem teto garantido. A configuração padrão agora deixa `enable_nat_gateway = false` e `enable_api_edge = false`. Assim, o plano-base cria somente a fundação sem recursos de custo horário de rede/borda: RDS pequeno privado, armazenamento, filas, DynamoDB sob demanda, ECR, Cognito, cluster ECS vazio e IAM. Para baixo volume, a ordem de grandeza é US$14–20/mês: RDS pequeno e armazenamento dominam; S3, SQS, DynamoDB, Cognito e ECR dependem de uso.

Uma jornada sempre ligada não cabe em US$30/mês dentro da arquitetura aprovada. Premissas de referência: duas tasks Fargate de 0,25 vCPU/0,5 GiB por 730h custam cerca de US$18; NAT em Ohio custa US$0,045/h mais US$0,045/GB (cerca de US$33 antes de dados); ALB e VPC Link adicionam custos horários. RDS, borda, logs, tráfego e Bedrock vêm além disso. A opção compatível para uma demonstração é habilitar borda e egress somente em uma janela curta e aprovada, sabendo que o Terraform não deve destruir recursos existentes automaticamente.

Para manter a meta, não habilite `enable_nat_gateway`, `enable_private_aws_endpoints` nem `enable_api_edge` sem uma estimativa revisada. Em Ohio, o NAT custa US$0,045/h mais tráfego; cinco endpoints de interface custam aproximadamente US$36,50/mês antes de tráfego (US$0,01/h cada), portanto não cabem na base de US$30 junto com RDS. Duas tasks Fargate de 0,25 vCPU/0,5 GiB custam aproximadamente US$0,024685/h juntas (cerca de US$18,02/mês contínuas; cerca de US$0,20 por oito horas), antes de logs e tráfego. A opção econômica é uma janela curta com NAT e tasks; a opção de endpoints é a mais restrita para AWS, mas excede a meta se ficar contínua. Faça uma estimativa no AWS Pricing Calculator e configure Budget/alertas antes do apply. Bedrock, AMP/AMG e Consult Center permanecem fora do plano-base.

## Roteiro de demonstração temporária

1. Com conta, região, crédito e destinatário de alerta revalidados, aplique o state bootstrap e depois a fundação com `enable_budget_alert = true`.
2. Publique as imagens por digest, habilite OIDC, `deploy_services = true`, `enable_api_edge = true` e, somente para a janela, `enable_nat_gateway = true`. Não habilite endpoints privados nessa opção econômica.
3. Confirme que uma task Java e uma Python estão estáveis; valide `/actuator/health`, proposta sintética, SQS, worker, resultado, PostgreSQL e DLQ. Capture apenas IDs sintéticos e métricas/logs sem conteúdo de PDF.
4. Ao fim da demonstração, não execute destruição automática. Primeiro registre custo, resultado e plano de limpeza; a proteção de exclusão do RDS exige revisão explícita antes de qualquer teardown.

## Fechar uma janela de demonstração preservando dados

1. Capture o último smoke e as filas/DLQs; registre o estado do RDS, endpoints e serviços ECS.
2. Se não houver mais demonstração imediata, reduza `desired_count` dos serviços ECS para zero por alteração revisada e mantenha o state/dados. Isso reduz Fargate, mas não interrompe NAT Gateway, ALB, VPC Link, RDS, armazenamento ou API Gateway.
3. Para remover custos de rede/borda, prepare um plano Terraform separado. NAT/ALB/VPC Link/API Gateway podem gerar novos IDs/URLs quando recriados; documente os valores novos e refaça smoke após restaurar a janela.
4. RDS deve permanecer protegido; parar/retomar ou excluir só com plano e política de retenção conferidos. Não remover bucket, filas, tabelas, logs nem snapshots como parte de limpeza automática.
5. Consultar Cost Explorer depois que a janela aparecer na fatura. A consulta de novembro feita em 29/11/2026 retornou zeros para linhas sem custo reconhecido e omitiu serviços que se sabe estarem ativos; não foi usada como comprovante de custo.

Não foi executado scale down nem teardown: a URL/API, os dados sintéticos e o ambiente continuam disponíveis para a demonstração até uma janela de limpeza combinada.

## Estado atual de observabilidade e segredo do bureau

AMP e ADOT fazem parte da infraestrutura ativa; o dashboard da POC roda no Grafana OSS local. Amazon Managed Grafana (AMG) não foi criado. AMP cobra por amostras, armazenamento e consultas; ADOT usa recursos das tasks Fargate, e X-Ray varia com o volume. O Cost Explorer de novembro ainda está estimado e omite esses serviços, então não representa a fatura consolidada. Fontes: [preço do Amazon Managed Grafana](https://aws.amazon.com/grafana/pricing/) e [preço do Amazon Managed Service for Prometheus](https://aws.amazon.com/prometheus/pricing/).

O adapter usa exclusivamente o ambiente público de homologação do Consult Center: a documentação oficial publica o token sandbox e três CPFs sintéticos de demonstração (completo/limpo/indisponível). Por isso, o token público tem fallback de configuração no `application.yml`; não é segredo de produção nem precisa ser rotacionado. A rota `POST /proposals/{id}/bureau` recebe o CPF no corpo JSON e o encaminha ao sandbox sem allowlist local; o provedor devolve dados estáticos apenas para seus documentos de teste. Credenciais de produção estão fora desta PoC e não devem ser colocadas no repositório. A role de execução mantém acesso ao segredo gerado pelo RDS somente.

Referências: [NAT Gateway](https://aws.amazon.com/vpc/pricing/), [Fargate](https://aws.amazon.com/fargate/pricing/), [RDS PostgreSQL](https://aws.amazon.com/rds/postgresql/pricing/), [Bedrock](https://aws.amazon.com/bedrock/pricing/).

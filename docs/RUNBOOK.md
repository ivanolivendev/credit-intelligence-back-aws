# Runbook local

1. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 integration` para validar S3, SQS, DynamoDB, DLQ e worker no LocalStack.
2. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 down` ao terminar.
3. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 contracts` para validar o bundle de contratos.
4. Use Maven isolado em `.tools/apache-maven-3.9.9/bin/mvn.cmd` para os testes Java. No ambiente Windows atual, o teste REST Assured/Testcontainers requer uma API Docker compatível com o cliente Java; o runner Ubuntu do CI fornece essa validação.

## Estado operacional AWS (2026-11-29)

- Conta-alvo `526808519005`, região `us-east-2`; state Terraform remoto ativo.
- ECS Java e Python estão em `1/1`; RDS está `available`; health público da API foi observado como `UP`.
- Cognito autenticado criou proposta sintética (`201`); o teste de autorização sem token retornou `401`.
- Adapter Consult Center sandbox foi implantado; rota autenticada para proposta sintética retornou HTTP 202, `AVAILABLE` e referência `consult-center-4042`, sem registrar saída bruta do bureau.
- Bedrock: a jornada AWS autenticada concluiu extração sintética, gravou `AI_ANALYSIS_RESULT/SUCCESS` no DynamoDB e drenou as filas requests/results; Java e Python ficaram 1/1 e sem erros Java recentes. O resultado foi consumido pelo Java. A API não expõe GET do dossiê, então não afirmar leitura direta do conteúdo persistido no PostgreSQL.
- Para repetir o fluxo completo, execute `powershell -ExecutionPolicy Bypass -File scripts/bedrock-smoke.ps1`; o prompt recebe a senha em `SecureString`, e o script não imprime senha, JWT ou texto do modelo. Para retomar uma proposta cuja extração já concluiu, use `-ExistingProposalId <UUID>`.
- AMP/ADOT estão ativos: tasks Java `:7` e Python `:5` em ECS 1/1, séries dos dois serviços e métrica Python com `outcome=success` verificadas. O código Python foi corrigido para configurar explicitamente o SDK e descarregar spans após cada mensagem; publique e implante esta versão antes de confirmar `intelligence-worker` no X-Ray. O dashboard local conectado ao AMP é a rota da POC; AMG/Organizations não são requisitos. Ver custo e evidências em `OBSERVABILITY.md`. A role GitHub OIDC já foi criada e sua trust restringe `main` pelos IDs imutáveis; o workflow federado ainda depende das variáveis GitHub `AWS_DEPLOY_ROLE_ARN` e `AWS_SMOKE_URL`. Rollback ECS manual foi exercitado por rollout temporário da revision 6 idêntica e retorno à revision 4; serviço estabilizou em 1/1, health `200`, rota protegida sem JWT `401`, target saudável. O rollback automático do workflow ainda não foi exercitado.

Antes de qualquer alteração AWS, confirme identidade, região, plano, duração e custo. Consulte `AWS_DEPLOYMENT.md` para limites e sequência da janela. Não use `terraform destroy` como limpeza automática: RDS tem proteção contra exclusão e qualquer teardown exige plano revisado que preserve dados necessários.

### Dashboard local da POC

Quando AWS Managed Grafana estiver bloqueado pela Organizations, o dashboard pode ser visualizado no Grafana OSS local conectado ao AMP existente. Inicie com `powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 start`; o comando confirma que a série de requisições Java está presente e informa se a série do worker já chegou ao AMP. Um worker novo só cria a série de mensagens após processar a primeira mensagem, portanto painéis do worker podem ficar vazios até então. Se a consulta worker falhar, o comando informa `UnknownAmpJobs` e mantém o dashboard disponível; corrija a consulta antes de depender dos painéis do worker. Não use `up` como health check nesta implantação: os sidecars fazem scrapes cruzados e podem publicar `up=0` junto de métricas válidas. Abra o endereço local informado pelo script. Para confirmar depois, execute `powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 status`; para parar o processo, execute `powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 stop`. O Grafana liga somente em loopback (`127.0.0.1`) e usa permissões de leitura; AMP e os demais recursos AWS continuam gerando custos de uso.

O Cost Explorer consultado para novembro retornou dados estimados, arredondados a US$ 0,00, e não listou Fargate/ECS, AMP ou X-Ray. Isso não confirma custo zero nem fecha a fatura; consulte `docs/OBSERVABILITY.md` e confira Billing após a consolidação do período.

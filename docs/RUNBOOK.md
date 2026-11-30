# Runbook local

1. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 integration` para validar S3, SQS, DynamoDB, DLQ e worker no LocalStack.
2. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 down` ao terminar.
3. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 contracts` para validar o bundle de contratos.
4. Use Maven isolado em `.tools/apache-maven-3.9.9/bin/mvn.cmd` para os testes Java. No ambiente Windows atual, o teste REST Assured/Testcontainers requer uma API Docker compatível com o cliente Java; o runner Ubuntu do CI fornece essa validação.

## Estado operacional AWS (2026-11-30)

- Conta-alvo `526808519005`, região `us-east-2`; state Terraform remoto ativo.
- ECS Java `:9` e Python `:8` estão em `1/1`, rollout `COMPLETED`; health público da API responde `UP`; sem token, `/proposals` retorna `401`.
- Cognito autenticado criou proposta sintética (`201`); o teste de autorização sem token retornou `401`.
- Adapter Consult Center sandbox foi implantado; a rota autenticada `POST /proposals/{id}/bureau` recebe `{"cpf":"..."}` e retorna HTTP 202/`AVAILABLE` para cenários completos/limpos, ou HTTP 503 para indisponibilidade upstream. O CPF é encaminhado sem allowlist e não é persistido nem registrado em logs.
- Bedrock: a jornada AWS autenticada concluiu extração sintética, gravou `AI_ANALYSIS_RESULT/SUCCESS` no DynamoDB e drenou as filas requests/results; Java e Python ficaram 1/1 e sem erros Java recentes. O resultado foi consumido pelo Java. A API não expõe GET do dossiê, então não afirmar leitura direta do conteúdo persistido no PostgreSQL.
- Para repetir o fluxo completo, execute `powershell -ExecutionPolicy Bypass -File scripts/bedrock-smoke.ps1`; o prompt recebe a senha em `SecureString`, e o script não imprime senha, JWT ou texto do modelo. Para retomar uma proposta cuja extração já concluiu, use `-ExistingProposalId <UUID>`.
- Para validar a rota publicada do Consult Center com as três fixtures documentadas, execute `powershell -ExecutionPolicy Bypass -File scripts/bureau-smoke.ps1 -PasswordFile .\analyst-password.txt`. O arquivo local é ignorado pelo Git; o script reutiliza a proposta sintética `0d65a7ce-a30c-475d-ba41-9b48708b569c` e imprime apenas rótulos/status esperados: COMPLETE `202`, CLEAN `202`, UNAVAILABLE `503`. Não imprime senha, JWT nem CPFs. Se não usar arquivo, omita `-PasswordFile` e digite a senha no prompt seguro. Para outra proposta sintética própria, passe `-ExistingProposalId <UUID>`.
- AMP/ADOT estão ativos; séries Java/Python e trace correlacionada Java→Python foram verificadas. O dashboard local conectado ao AMP é a rota da POC; AMG/Organizations não são requisitos. Deploy OIDC pela `main` terminou com sucesso no workflow `46350625699`; uma falha anterior de smoke acionou e confirmou rollback automático. Ver custo e evidências em `OBSERVABILITY.md`.

Antes de qualquer alteração AWS, confirme identidade, região, plano, duração e custo. Consulte `AWS_DEPLOYMENT.md` para limites e sequência da janela. Não use `terraform destroy` como limpeza automática: RDS tem proteção contra exclusão e qualquer teardown exige plano revisado que preserve dados necessários.

### Dashboard local da POC

Quando AWS Managed Grafana estiver bloqueado pela Organizations, o dashboard pode ser visualizado no Grafana OSS local conectado ao AMP existente. Inicie com `powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 start`; o comando confirma que a série de requisições Java está presente e informa se a série do worker já chegou ao AMP. Um worker novo só cria a série de mensagens após processar a primeira mensagem, portanto painéis do worker podem ficar vazios até então. Se a consulta worker falhar, o comando informa `UnknownAmpJobs` e mantém o dashboard disponível; corrija a consulta antes de depender dos painéis do worker. Não use `up` como health check nesta implantação: os sidecars fazem scrapes cruzados e podem publicar `up=0` junto de métricas válidas. Abra o endereço local informado pelo script. Para confirmar depois, execute `powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 status`; para parar o processo, execute `powershell -ExecutionPolicy Bypass -File scripts/local-grafana.ps1 stop`. O Grafana liga somente em loopback (`127.0.0.1`) e usa permissões de leitura; AMP e os demais recursos AWS continuam gerando custos de uso.

O Cost Explorer consultado para novembro retornou dados estimados, arredondados a US$ 0,00, e não listou Fargate/ECS, AMP ou X-Ray. Isso não confirma custo zero nem fecha a fatura; consulte `docs/OBSERVABILITY.md` e confira Billing após a consolidação do período.

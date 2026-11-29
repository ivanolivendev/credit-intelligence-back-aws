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
- Bedrock: chamada pelo perfil Geo Nova Micro, executada em task Fargate descartável com a role do worker Python e métricas sintéticas, terminou com sucesso. Falta validar o caminho de fila/resultados até a proposta; não declarar a explicação integrada antes dessa evidência.
- Para validar o caminho completo depois de fornecer a senha localmente no prompt seguro: `powershell -ExecutionPolicy Bypass -File scripts/bedrock-smoke.ps1`. O script usa a fixture sintética versionada, cria uma proposta de smoke e verifica extração, análise, resposta do worker Bedrock e drenagem das filas; ele não imprime senha, JWT nem texto do modelo.
- AMP/AMG/ADOT e exportação de traces não estão implantados. O rollback ECS e o deploy por GitHub OIDC também não foram exercitados.

Antes de qualquer alteração AWS, confirme identidade, região, plano, duração e custo. Consulte `AWS_DEPLOYMENT.md` para limites e sequência da janela. Não use `terraform destroy` como limpeza automática: RDS tem proteção contra exclusão e qualquer teardown exige plano revisado que preserve dados necessários.

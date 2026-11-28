# Runbook local

1. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 integration` para validar S3, SQS, DynamoDB, DLQ e worker no LocalStack.
2. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 down` ao terminar.
3. Execute `powershell -ExecutionPolicy Bypass -File scripts/harness.ps1 contracts` para validar o bundle de contratos.
4. Use Maven isolado em `.tools/apache-maven-3.9.9/bin/mvn.cmd` para os testes Java. O teste REST Assured/Testcontainers requer uma API Docker compatível com o cliente Java; o Docker Desktop atual não a fornece.

Não use `terraform apply` sem conta, região e custo AWS autorizados. O smoke AWS permanece indisponível até o deploy autorizado.

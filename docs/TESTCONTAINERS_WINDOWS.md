# Testcontainers no Docker Desktop para Windows

Docker Desktop 29.7.2 anuncia API mínima 1.40. Com Testcontainers 1.21.3 e docker-java 3.4.2, a negociação automática pelo named pipe pode usar uma API antiga e retornar HTTP 400 em `/info`, apesar de `docker info` funcionar.

No perfil Windows que executa Maven, crie ou mantenha `C:\Users\<usuario>\.docker-java.properties` com:

```properties
api.version=1.44
```

Isso força uma versão compatível apenas para o cliente docker-java. Não habilite o daemon TCP, não exponha a porta 2375 e não registre credenciais nesse arquivo. A configuração Testcontainers existente continua usando `NpipeSocketClientProviderStrategy`.

Validação:

```powershell
cd backend-java
..\.tools\apache-maven-3.9.9\bin\mvn.cmd -q test
```

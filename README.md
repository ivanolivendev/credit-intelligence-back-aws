# Credit Intelligence — bootstrap autônomo de engenharia — V2

**27/11/2026 · projeto demonstrativo para entrevista · backend only**

Este pacote é o desenho inicial do novo esqueleto de repositório. Não é uma aplicação executável, nem contém infraestrutura provisionada. Preserve a PoC anterior em uma branch/tag e compare seu código com os contratos antes de reutilizá-lo.

## Ordem de leitura
1. [ARCHITECTURE.md](ARCHITECTURE.md): fonte oficial das decisões.
2. [DECISIONS.md](DECISIONS.md): decisões confirmadas e parâmetros ainda abertos.
3. [AGENTS.md](AGENTS.md): instruções obrigatórias para o Codex.
4. [BACKLOG.md](BACKLOG.md): incrementos verticais.
5. [docs/HARNESS.md](docs/HARNESS.md): sete skills e método de execução.
6. [contracts/README.md](contracts/README.md): contratos mínimos propostos.
7. [PROGRESS.md](PROGRESS.md): estado real e handoff.

## Estrutura-alvo
```
backend-java/       Credit Core (Java 21/Spring Boot)
backend-python/     Intelligence Service (Python/FastAPI)
infra/              Terraform AWS
contracts/          OpenAPI e JSON Schema
tests/              integração ponta a ponta
scripts/            comandos determinísticos do harness
.github/workflows/  CI e CD
.codex/agents/      agentes nativos e configuração de modelos
docs/               documentação técnica enxuta
```

## Iniciar sem digitar prompts (Windows)
1. Extraia o ZIP na raiz de um repositório novo e vazio.
2. Com Codex CLI instalado e autenticado, dê dois cliques em `START_CODEX.cmd`.
3. O launcher envia `RUN_PROJECT.md` ao Codex, com a missão inteira. Se a sessão terminar antes da conclusão, execute o mesmo launcher; o agente retoma pelo PROGRESS.md.
Alternativamente, se usar o aplicativo do Codex, abra o repositório e envie uma única instrução: **Execute RUN_PROJECT.md integralmente.** Não é necessário enviar cada tarefa separadamente.

No Linux/macOS: `bash START_CODEX.sh`. Não ocorre execução só por extrair o ZIP. Permissões, disponibilidade de ferramentas, limites do plano e logins externos continuam aplicáveis. O launcher não ignora mecanismos de segurança. Consulte RUN_PROJECT.md para a missão integral.

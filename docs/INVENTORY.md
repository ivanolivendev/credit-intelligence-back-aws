# Inventário local — B01

Data: 27/11/2026 (America/Sao_Paulo).

| Componente | Estado | Decisão de reuso |
|---|---|---|
| PoC anterior | Não presente no workspace | Não bloqueia; implementar o blueprint aprovado. |
| Git | Instalado; repositório sem commits locais; `origin` configurado, mas `origin/main` indisponível | Criada branch `codex/b01-inventory`; commits e PR dependem de identidade Git e acesso remoto. |
| Java | Temurin 21.0.12 | Compatível com Credit Core; Maven ainda não instalado. |
| Python | 3.15.2 via `py -3` | Compatível com Intelligence Service; dependências serão isoladas em ambiente local. |
| Docker | CLI presente, daemon indisponível | Usar apenas quando o daemon estiver ativo; não criar infraestrutura AWS. |
| Terraform | Ausente | Bloqueia validação Terraform até instalação aprovada. |
| AWS CLI | Presente, `sts get-caller-identity` indisponível | Não executar plan/apply/smoke AWS. |
| GitHub CLI | Ausente | Não criar Issue/PR por CLI. |

O harness é `scripts/harness.py`, com invólucros PowerShell e POSIX. Seus comandos são a interface única para desenvolvimento e CI.

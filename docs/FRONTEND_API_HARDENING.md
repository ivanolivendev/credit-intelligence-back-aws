# Contract hardening e orientação para o harness frontend

## Resumo da auditoria recebida

A análise da outra IA separou corretamente a arquitetura idealizada do estado do código. Os achados abaixo são válidos e agora estão refletidos no contrato e no handoff:

| Tema | Comportamento do backend | Impacto na interface |
|---|---|---|
| `COMPLETED` | Indica extração do PDF concluída. | Não significa que análise financeira/explicação Bedrock estejam prontas. Consultar `analysisStatus` separadamente. |
| Birô | Retorna `AVAILABLE` e referência do Consult Center. | Não apresentar score, restrições ou relatório que a API não entrega. |
| Análise | É iniciada por `POST /proposals/{id}/analyze`. | A UI deve oferecer uma ação explícita depois da extração; não presumir análise automática. |
| Cognito | JWT e RBAC no backend; Terraform agora configura Hosted UI, Authorization Code + PKCE e URLs locais configuráveis. | Fluxo web real depende de aplicar Terraform e validar callback/logout/CORS do frontend. Postman/password smoke não substitui PKCE. |
| REST | OpenAPI antigo anunciava leituras/upload que não existiam. | OpenAPI desta branch agora corresponde às rotas implementadas. |

## O que esta branch implementa

- `POST /proposals/uploads`: cria proposta `DRAFT` e devolve chave gerada pelo servidor e URL PUT S3 assinada por 5 minutos.
- Upload binário do navegador diretamente ao S3 com `Content-Type: application/pdf`; sem credencial AWS no cliente.
- `POST /proposals/{id}/submit`: verifica objeto, tipo, assinatura `%PDF-` e tamanho até 10 MiB antes de enfileirar extração.
- `GET /proposals?page=0&size=20`: lista paginada e ordenada; analista vê suas propostas não arquivadas, admin vê todas não arquivadas.
- `GET /proposals/{id}`: leitura autorizada, estado, dados normalizados da extração, resultado do birô, dossiê/explicação e decisão sem expor `ownerId` ou chave S3.
- Estado público separado: `status` da proposta, `extractionStatus` e `analysisStatus`; falha de extração inclui `extractionErrorCode`. Os dados financeiros normalizados são persistidos e retornados em `extractedData` para revisão do analista.
- Análise repetida bloqueada para não gerar chamadas Bedrock duplicadas acidentalmente.
- Erros de domínio como `application/problem+json`; validação de entradas financeiras e motivo de arquivamento.
- CORS de API e S3 com origens HTTPS explícitas (localhost liberado apenas para desenvolvimento), Hosted UI Cognito e OAuth Authorization Code + PKCE configuráveis em Terraform.
- Postman atualizado com criação da URL, upload manual do PDF, listagem e consulta/polling.

O `POST /proposals` antigo, que aceita `documentKey` fornecido pelo chamador, fica restrito a harness local sem autenticação real. Cliente browser/AWS deve usar `/proposals/uploads`.

## Jornada de integração esperada

1. Redirecionar para o Hosted UI Cognito com Authorization Code + PKCE; validar estado/nonce e usar access token nas chamadas API.
2. `POST /proposals/uploads` com `fileName` e `contentType`.
3. Fazer `PUT` dos bytes PDF na `uploadUrl`, usando o `Content-Type` assinado. Esta chamada vai direto ao S3, não ao `base_url` da API.
4. `POST /proposals/{id}/submit`; receber `202` e iniciar polling do detalhe com backoff.
5. Aguardar `extractionStatus=COMPLETED`. Em `FAILED`, mostrar o código de erro e não liberar análise.
6. Consultar birô por ação explícita quando desejado. A tela só pode mostrar disponibilidade/referência retornadas.
7. Executar `POST /analyze` explicitamente com os campos financeiros disponíveis; mostrar cálculo determinístico e polling até `analysisStatus=COMPLETED` ou `FAILED`.
8. Exibir a decisão como ainda não tomada e permitir `APPROVED`/`REJECTED` depois que o cálculo determinístico estiver salvo. A explicação Bedrock pode estar pendente/indisponível e não decide aprovação. Arquivamento é ação administrativa separada.

## Planejamento recomendado para a outra IA

O texto recebido propõe um harness modular e é uma boa direção. Trate a tecnologia/estrutura como hipótese: primeiro descubra se já existe frontend, versão de Angular, design skill e pipeline antes de instalar dependências ou criar skills. Não copie o harness inteiro sobre um repositório existente.

### Fases e gates

| Fase | Resultado verificável |
|---|---|
| Discovery | Inventário de frontend, stack, dependências, pipeline, skill visual e ambiente; matriz funcional → contrato → teste. Nenhuma tela marcada como integrada sem rota real. |
| Contract hardening | Gerar cliente a partir deste OpenAPI; conferir DTOs, auth, erros, estados e upload S3; validar deploy/API base. |
| Fundação | Configuração por ambiente, cliente HTTP tipado, interceptors, sessão Cognito PKCE, guards, layout e tratamento de erro. Build executável antes de features. |
| Design system | Componentes compartilhados de navegação, header, tabela, badges, cards, formulários, loading, erro/vazio, diálogo e toast. |
| Fatias verticais | Login → lista → novo PDF → extração/status → birô → cálculo/explicação → decisão humana → archive admin. Em cada fatia: UI, integração, estados, testes e revisão visual. |
| Hardening | Revisão independente de arquitetura, segurança/PII, dependências, cobertura, a11y, performance, responsividade e regressão visual. |
| Entrega | Build, quality gates, E2E, screenshots/evidências, documentação de execução e limitações reais. |

### Recomendações visuais recebidas

Preservar a skill visual já existente, se houver. A proposta recebida sugere paleta Graphite `#11131B`, surfaces `#1B1E2B`, borders `#303548`, inteligência `#8B5CF6`, dados `#22D3EE`, texto `#F1F3F9`, sucesso `#34D399`, atenção `#FBBF24`, risco `#F87171`; Manrope para títulos/indicadores, Inter para interface e Lucide Angular. Validar contra a referência visual original antes de tratá-la como decisão final.

Viewport de revisão sugerido: desktop 1440×900, tablet 768×1024, mobile 390×844. Verificar screenshot e interações reais, overflow, erros do console, teclado/foco e acessibilidade automatizada; testes de código isolados não comprovam qualidade visual.

### Gates de qualidade propostos

Build de produção e typecheck verdes; testes aprovados; cobertura inicial sugerida ≥80% linhas e ≥70% branches; ESLint sem erros; complexidade por função ≤15; sem dependências circulares/violações arquiteturais; sem achados críticos/graves de acessibilidade; vulnerabilidades altas/críticas aplicáveis tratadas; jornadas E2E essenciais verdes. Esses valores são proposta da análise recebida: o agente deve comparar com o CI existente e registrar qualquer ajuste necessário em vez de remover gates para obter verde.

Skills sugeridas na análise: contract engineer, frontend architect, skill visual existente, feature engineer, security engineer, test engineer, visual QA e quality engineer. Descobrir as skills disponíveis no ambiente Codex; não fabricar caminhos/modelos que a instalação não oferece.

## Pendências para declarar integração AWS pronta

- Build desta branch, CI, revisão e deploy; novas rotas não foram aplicadas na AWS nesta tarefa.
- Aplicar Terraform para Cognito domain/OAuth, CORS de API e bucket. Callback/logout URLs e origins de produção devem ser definidos pelo repositório frontend.
- Validar login Hosted UI PKCE, upload S3 CORS e todo o ciclo autenticado no browser.
- O limite 10 MiB é verificado após PUT no submit; ele rejeita o documento mas não impede o objeto maior de ocupar S3. Para impor limite antes do armazenamento, substituir PUT assinado por política S3 POST com `content-length-range` ou controle equivalente.
- O contrato não fornece detalhes de score/restrições do birô. A UI precisa representar somente o que o sandbox fornece.
- Análise continua explícita no endpoint atual, divergindo da descrição de automação na arquitetura original. Esta alteração documenta o comportamento existente e não altera essa regra de negócio.

## Referências

- `contracts/openapi.json` — REST nesta branch.
- `contracts/README.md` — jornada e estados.
- `docs/FRONTEND_HANDOFF.md` — endpoint/payload e orientações para o agente frontend.
- `backend-java/src/main/java/com/creditintelligence/core/ProposalController.java` — controller.
- `infra/variables.tf` e `infra/main.tf` — Cognito, callback URLs e CORS.

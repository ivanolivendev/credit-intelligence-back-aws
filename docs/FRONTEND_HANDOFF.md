# Handoff para construir e endurecer o frontend

Este documento descreve o backend existente nesta branch para a IA/agente que vai construir o frontend. Não inventar rotas nem tratar propostas sintéticas como dados reais. As novas APIs abaixo ainda precisam de build, CI, merge e deploy para aparecerem na AWS.

## Produto e limites

- Credit Intelligence é uma PoC demonstrativa de análise de crédito. Use somente dados e documentos sintéticos.
- O Credit Core Java é a fonte de verdade para propostas, propriedade, cálculos e decisão humana. O serviço Python faz extração e explicações auxiliares.
- O Consult Center é usado no sandbox. A decisão de crédito é sempre humana; nem a regra financeira nem Bedrock aprovam/reprovam automaticamente.
- Esta branch implementa upload S3 pré-assinado, listagem paginada, detalhe/polling e estados independentes de extração/análise. `contracts/openapi.json` foi reconciliado com o controller.

## Ambientes atuais

| Ambiente | Endereço | Observação |
|---|---|---|
| API AWS demo | `https://u0wm6bal2a.execute-api.us-east-2.amazonaws.com` | Base usada pela coleção Postman; pode mudar após recriação da borda AWS. |
| Cognito | Região `us-east-2`; User Pool `us-east-2_SjumT3qQB`; App Client `5ee1lh6ag4lofdbsed4jdigg7r` | Terraform prepara OAuth Authorization Code + PKCE e Hosted UI; exige apply com callback/logout URLs do frontend. |
| Consult Center | sandbox v3 | Chamado pelo backend Java; o navegador nunca deve chamar o fornecedor diretamente nem receber a chave `APITOKEN`. |

Não incluir senha, JWT, credenciais AWS, chave Consult Center ou dados de clientes no código, fixtures versionadas, analytics, logs do navegador ou mensagens de erro. Use variáveis locais não commitadas para desenvolvimento.

## Autenticação e autorização

- As rotas `/proposals/**` exigem JWT Cognito válido no header `Authorization: Bearer <access-token>`.
- O backend espera um **access token** Cognito (`token_use=access`), com emissor do User Pool e App Client esperado. Não enviar ID token no lugar do access token.
- O grupo Cognito `analyst` vira `ROLE_ANALYST`; o grupo `admin` vira `ROLE_ADMIN`.
- Analista só opera propostas próprias. `POST /proposals/{id}/archive` exige admin. A UI deve ocultar/indicar ações sem permissão, mas o backend continua sendo a autoridade.
- `GET /actuator/health` é público. `/actuator/prometheus` é operacional/interno e não faz parte do frontend.
- Não confiar em `X-Analyst` para identidade: em AWS a identidade vem do JWT. Nunca colocar o grupo/owner apenas em estado do cliente.
- A conta de demonstração conhecida é `poc.analyst@example.com`; não embutir sua senha no app.
- O SPA deve usar Hosted UI Cognito com Authorization Code + PKCE; não usar `USER_PASSWORD_AUTH` no navegador. Configurar callback/logout URLs e origins CORS reais antes do apply. Nenhuma alteração AWS foi aplicada nesta branch.

## Endpoints realmente implementados

Todas as rotas abaixo usam JSON quando indicado. `proposalId` é UUID. As novas rotas só estarão na AWS após o deploy desta branch.

### Health

`GET /actuator/health` — público; resposta esperada `200`:

```json
{"status":"UP"}
```

### Criar proposta e obter URL de upload

`POST /proposals/uploads` — analyst/admin:

```json
{"fileName":"application.pdf","contentType":"application/pdf"}
```

Retorna `201` com `proposalId`, `status: DRAFT`, chave S3 gerada pelo servidor, `uploadUrl` e validade de 300 segundos. Envie os bytes por `PUT {{uploadUrl}}` com `Content-Type: application/pdf`; não faça upload pelo API Gateway. A origin do browser precisa estar na allowlist CORS da API e do bucket. No submit o servidor valida assinatura `%PDF-`, Content-Type e tamanho máximo 10 MiB.

### Criar proposta legada (somente harness local)

`POST /proposals` aceita `documentKey` apenas na configuração local sem autenticação real. Chamadas AWS autenticadas são rejeitadas; use `/proposals/uploads` no frontend.

```json
{"documentKey":"proposals/<chave-de-objeto-s3.pdf>"}
```

Resposta:

```json
{"proposalId":"<uuid>","status":"DRAFT"}
```

### Solicitar extração

`POST /proposals/{proposalId}/submit` — analyst/admin; sem body; resposta `202`:

```json
{"proposalId":"<uuid>","status":"PENDING"}
```

O controller atual também retorna `extractionStatus: PENDING`:

```json
{"proposalId":"<uuid>","status":"PENDING","extractionStatus":"PENDING"}
```

Confirma que o PDF está no S3 e enfileira processamento. Faça polling de `GET /proposals/{id}` para acompanhar `extractionStatus` (`PENDING`, `COMPLETED`, `FAILED`) e eventual `extractionErrorCode`. `GET /proposals?page=0&size=20` lista propostas paginadas; analistas veem as próprias, admins veem todas não arquivadas.

O GET de detalhe retorna também `extractedData` (quatro campos financeiros normalizados), resultado simples do birô, dossiê/explicação e decisão. Não expõe `ownerId` nem chave S3. Use os campos extraídos para pré-preencher o formulário de análise e permita revisão/edição pelo analista.

### Consultar birô

`POST /proposals/{proposalId}/bureau` — analyst/admin; consulta manual; body:

```json
{"cpf":"<cpf informado pelo analista>"}
```

O backend encaminha o CPF recebido ao sandbox sem allowlist local e persiste somente status/referência, não o CPF. Não colocar CPF em URL, analytics, console ou logs. Tratar respostas:

| HTTP | Significado |
|---|---|
| `202` | consulta disponível; exemplo `{"status":"AVAILABLE","reference":"consult-center-4042"}` |
| `400` | CPF ausente/inválido ou rejeitado pelo sandbox |
| `401` | token ausente/inválido |
| `403` | usuário sem grupo autorizado |
| `404` | proposta não existe ou não pertence ao analista |
| `503` | sandbox indisponível; resposta pode vir sem corpo |

As três fixtures públicas usadas no smoke são `11144477735` (COMPLETE), `52998224725` (CLEAN) e `50250250284` (UNAVAILABLE). São dados sintéticos de homologação; não restringir a UI a esses valores. O usuário pode informar outro CPF conforme os limites do sandbox.

### Calcular análise financeira

`POST /proposals/{proposalId}/analyze` — analyst/admin. Só funciona quando a extração está `COMPLETED`. Body:

```json
{
  "monthlyIncome": 5000,
  "monthlyExpenses": 1200,
  "monthlyObligations": 800,
  "requestedInstallment": 1000
}
```

Resposta síncrona contém capacidade, DTI, `decision: null` e `explanationStatus: PENDING`. Consulte o GET de detalhe até `analysisStatus` ser `COMPLETED` ou `FAILED` para ler a explicação. Uma segunda solicitação de análise é rejeitada para evitar chamada Bedrock duplicada.

```json
{"capacity":2000.00,"debtToIncomeRatio":0.36,"decision":null,"explanationStatus":"PENDING"}
```

Regra demonstrativa: renda disponível = renda − despesas − obrigações; capacidade = renda disponível − parcela solicitada; DTI = (obrigações + parcela solicitada) / renda. Valores são sintéticos. A rota também solicita explicação assíncrona ao serviço de IA; use GET detalhe para obtê-la depois. Não apresentar `decision: null` como aprovação.

### Registrar decisão humana

`POST /proposals/{proposalId}/decision` — analyst/admin; body:

```json
{"decision":"APPROVED"}
```

Valores aceitos: `APPROVED` ou `REJECTED`. Resposta `200` sem corpo. Só aceita depois da extração e do cálculo determinístico. A explicação Bedrock pode estar pendente ou indisponível; ela é complementar. A decisão continua sendo ação explícita do analista. O cliente deve pedir confirmação antes do envio e atualizar a tela após sucesso.

### Arquivar proposta

`POST /proposals/{proposalId}/archive` — somente admin; body:

```json
{"reason":"<justificativa>"}
```

Resposta `200` sem corpo. É arquivamento lógico/auditado, não exclusão física. O motivo é obrigatório.

## Erros e comportamento de interface

- `401`: solicitar novo login; não repetir indefinidamente a mutação que falhou.
- `403`: mostrar falta de permissão; não tratar como erro transitório.
- `404`: recurso ausente ou fora do escopo do usuário; evitar revelar existência de proposta de outro analista.
- `400`: entrada ou documento inválido.
- `409`: regra/estado incompatível ou tentativa de submit antes do upload.
- `503` na consulta do birô: oferecer nova tentativa iniciada pelo usuário e não substituir o resultado por “sem restrições”.
- Correlation ID: backend aceita/retorna `X-Correlation-Id`; incluir um identificador por operação se útil ao suporte, sem incluir CPF, token ou dados financeiros nele.
- Erros de domínio retornam `application/problem+json` com detalhes genéricos; a UI deve evitar mostrar resposta interna ou stack trace.

## Pré-requisitos antes da integração browser real

Antes de declarar a jornada frontend ponta a ponta pronta:

1. Aplicar Terraform com as URLs de callback/logout e origins de produção; configurar o domínio Hosted UI Cognito.
2. Buildar, passar CI, mergear e publicar as rotas novas. Não foi feito deploy AWS nesta tarefa.
3. O PUT pré-assinado só verifica limite de 10 MiB em `/submit`, depois que o upload ocorreu. Para impedir até o armazenamento de objetos acima do limite, evoluir para política S3 POST com `content-length-range`.
4. `status=COMPLETED` significa extração finalizada. `analysisStatus`/`dossier.explanationStatus` acompanham a etapa explícita de análise e explicação.
5. O resultado do birô é somente `AVAILABLE` e referência; não há score ou relatório de restrições no contrato do adapter.
6. Validar renovação/expiração do token Cognito e CORS browser no ambiente real.

Não criar mocks de sucesso que pareçam persistidos no ambiente AWS. Se o frontend precisar ser construído antes dessas APIs, identificar claramente qualquer stub local como simulação e manter seus dados fora de demonstrações cloud.

## Diretrizes de segurança e qualidade do frontend

- Renderizar dados como texto; escapar conteúdo de documento/explicação. Não executar HTML vindo do backend/Bedrock.
- Não persistir CPF completo, PDF, tokens ou dados financeiros em logs, analytics, URLs, breadcrumbs ou storage durável do browser.
- Minimizar PII: mascarar CPF após entrada e limpar o campo após a requisição, se o fluxo permitir.
- Operações de decisão e arquivamento exigem confirmação explícita; indicar autor e resultado após resposta confirmada.
- Estados acessíveis: loading, vazio, erro recuperável, indisponibilidade do fornecedor, sucesso assíncrono, sessão expirada e sem permissão; suporte a teclado/leitor de tela e foco em diálogos.
- Desabilitar duplo envio enquanto uma mutação está pendente; não fazer retry automático de decisão, archive ou consulta paga/externa sem política clara.
- Manter UI desacoplada dos detalhes Cognito/API com um cliente tipado gerado do OpenAPI atualizado; nunca assumir que uma rota existe só porque está no contrato atual desatualizado.

## Referências no repositório

- `backend-java/src/main/java/com/creditintelligence/core/ProposalController.java` — rotas reais.
- `backend-java/src/main/java/com/creditintelligence/core/ApiSecurityConfiguration.java` e `CognitoAuthoritiesConverter.java` — JWT e RBAC.
- `backend-java/src/main/java/com/creditintelligence/core/PersistentProposalService.java` — regras de estado e pré-condições.
- `contracts/FINANCIAL_RULES.md` — fórmula demonstrativa.
- `contracts/openapi.json` — contrato atualizado nesta branch; use para geração de cliente após validar/deployar a revisão correspondente.
- `postman/Credit-Intelligence.postman_collection.json` e `postman/Credit-Intelligence-AWS.postman_environment.json` — requests de exploração; não são especificação completa.

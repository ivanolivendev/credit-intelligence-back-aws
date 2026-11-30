# Contratos mínimos — proposta para B02
As rotas exatas e campos são sugestões para implementar os comportamentos aprovados, não extensão de escopo.

## REST (Java)
- POST /proposals: cria proposta e retorna identificador e URL pré-assinada para envio do único PDF (201).
- PUT na URL S3: upload privado autorizado.
- POST /proposals/{id}/submit: confirma arquivo no S3 e registra Outbox; retorna 202 com id, status PENDING e Location de consulta. Submissão repetida não cria novos trabalhos inadvertidamente.
- GET /proposals: lista propostas próprias; admin lista geral.
- GET /proposals/{id}: dados, status PENDING/COMPLETED, dossiê quando disponível, decisão nullable, indicação de falha quando aplicável.
- POST /proposals/{id}/bureau: recebe `{"cpf":"..."}`, encaminha o CPF fornecido ao sandbox sem allowlist local e persiste apenas status/referência; a análise automática roda quando os dados obrigatórios estiverem disponíveis.
- POST /proposals/{id}/decision: APPROVED ou REJECTED, analista proprietário, dossiê disponível.
- POST /proposals/{id}/archive: admin com justificativa, não apaga.
- JWT obrigatório; Swagger UI restrito; login via Cognito, não criar autenticação própria.
- Erros mínimos: 400, 401, 403/404 conforme política de não exposição, 409 para conflito e 503 para indisponibilidade. Padronizar resposta sem dados sensíveis.

A criação/submit em duas chamadas é detalhe técnico do upload pré-assinado, mantendo para o analista uma operação lógica de envio. Validar antes da implementação; se não for necessária URL pré-assinada no MVP, não alterar decisão sem aprovação.

## SQS
Duas filas principais `intelligence-requests`, `intelligence-results` + respectivas DLQs. Envelope proposto em message.schema.json. Payload específico por tipo deverá ter schema em B02. Para extração, incluir S3 object key e versão/checksum quando disponível; para análise IA, dados estruturados mínimos ou referência. Resultados incluem status de sucesso/falha, campos normalizados ou resumo da IA e código de erro sem segredos. Trace context e correlationId via atributo/envelope conforme instrumentação. operationId é estável em redeliveries e muda em nova análise intencional. Java e Python validam o contrato.

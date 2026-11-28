# Roteiro de demonstração

1. Apresente `ARCHITECTURE.md` e a separação Credit Core/Intelligence Service.
2. Demonstre a jornada local: proposta e Outbox Java, relay SQS, extração Python, DynamoDB, resultado idempotente e estado `COMPLETED`.
3. Mostre o redrive testado para DLQ após três entregas e a atomicidade PostgreSQL de proposta/Outbox.
4. Mostre cálculo determinístico, dossiê com explicação local e decisão humana separada.
5. Diferencie claramente LocalStack/mock de AWS, Consult Center e Bedrock reais; estes exigem credenciais/sandbox autorizados.

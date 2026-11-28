# Intelligence Service

`intelligence.service.ExtractionService` is the local processing core. It represents S3 with an in-memory object port and DynamoDB conditional idempotency with an operation/revision key. The production adapter boundary is reserved for S3, SQS and DynamoDB; no PostgreSQL access is permitted here.

The FastAPI adapter is exposed as `intelligence.api:app` after installing the project dependencies in an isolated environment.

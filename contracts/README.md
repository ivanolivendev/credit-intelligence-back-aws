# REST and message contracts

`openapi.json` is the REST source of truth for this branch. It now describes the Java controller, including paged reads, presigned PDF upload, asynchronous states, authorization, and error responses. The deployed AWS endpoint will not expose these changes until the application and Terraform revisions are built and deployed.

## Proposal workflow

1. Cognito SPA login uses the User Pool Hosted UI with OAuth Authorization Code + PKCE. The frontend receives an access token and sends `Authorization: Bearer <access-token>`.
2. `POST /proposals/uploads` creates an owner-scoped DRAFT and returns a short-lived S3 presigned PUT URL. The browser uploads one synthetic PDF directly to S3 with `Content-Type: application/pdf`.
3. `POST /proposals/{id}/submit` verifies the uploaded object, including PDF signature and maximum 10 MiB, then writes the extraction request through the existing Outbox/SQS flow and returns `202`.
4. `GET /proposals` provides a paginated list; `GET /proposals/{id}` is the detail and polling resource. Successful extraction returns normalized `extractedData` for analyst review. Analysts only see their proposals. Admins can list/read all and archive; operational mutations remain owner-scoped.
5. `status` describes the proposal/extraction lifecycle (`DRAFT`, `PENDING`, `COMPLETED`). `extractionStatus` independently reports `NOT_STARTED`, `PENDING`, `COMPLETED`, or `FAILED`. `analysisStatus` independently reports `NOT_STARTED`, `PENDING`, `COMPLETED`, or `FAILED`.
6. Financial analysis is an explicit `POST /proposals/{id}/analyze` action after extraction. Prefill the form from `extractedData`, let the analyst review/edit it, then send the request. Java returns deterministic financial values and queues the Bedrock explanation. Poll detail for the persisted dossier and explanation.
7. Human decision remains a separate explicit POST after deterministic analysis is stored. The Bedrock explanation may still be pending/unavailable; it is complementary. There is no automatic approval or rejection.

The legacy `POST /proposals` accepting an arbitrary `documentKey` remains only for the local integration harness. Authenticated callers are rejected; browser clients must use `/proposals/uploads`.

## Browser configuration

Terraform configures exact API Gateway and S3 CORS origins through `frontend_allowed_origins`, and Cognito callback/logout URLs through their respective variables. Defaults cover local development on ports 3000 and 4200. Replace/add the deployed frontend's HTTPS origin before applying production-like settings. OAuth callback URL defaults are local-only. The Cognito hosted UI base URL is available as the `cognito_hosted_ui_url` Terraform output.

No Terraform apply or AWS deployment is part of this code change. Configure callback/logout values and deploy the API before attempting a real browser integration.

## State and bureau limits

- Proposal `COMPLETED` means PDF extraction succeeded. It does not mean financial analysis or Bedrock explanation is complete.
- Consult Center returns `AVAILABLE` plus a reference, not a bureau report, score, or restrictions. Its sandbox failure maps to HTTP 503.
- Errors from domain operations use RFC 9457 `application/problem+json`; auth failures remain Spring Security responses.
- Keep request/message schemas in `messages/`; PDF contents and CPF values do not belong in message envelopes or logs.

Message schemas are versioned independently under `messages/`. The Java service owns PostgreSQL; Python owns extraction/AI processing and operational idempotency data.

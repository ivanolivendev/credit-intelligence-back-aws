# Terraform AWS — PoC

This provisions the approved PoC foundation in `us-east-2`: private network, RDS PostgreSQL, S3, SQS/DLQs, DynamoDB, ECR, Cognito, CloudWatch, IAM roles and an ECS cluster. The defaults do **not** create a runnable workload, charged interface endpoints, NAT, ALB, VPC Link or API Gateway.

## Deployment controls

`deploy_services = true` creates exactly one fixed Fargate task for Java and one for the Python SQS worker. It rejects mutable image tags: `java_image` and `python_image` must use ECR `@sha256` digests. Both tasks are private, have no public IP, and receive only task-role permissions. The Java task receives the RDS username/password through the RDS-managed secret; no database secret is present in Terraform inputs.

One egress route is required before services can be created:

- `enable_nat_gateway = true`: temporary NAT with HTTPS-only task egress. It supports AWS APIs and an approved external sandbox, but is charged by hour and data processed.
- `enable_private_aws_endpoints = true`: interface endpoints for ECR API/DKR, CloudWatch Logs, SQS and Secrets Manager; S3 and DynamoDB use free gateway endpoints. This is the tighter AWS-only path but the five interface endpoints have recurring hourly charges and do not provide access to an external sandbox.

The settings may coexist only when a separately approved external sandbox needs NAT. Do not enable either path for an idle foundation.

`enable_github_oidc = true` creates an Actions OIDC provider and a deployment role restricted to the immutable GitHub subject `repo:ivanolivendev@133616314/credit-intelligence-back-aws@1474837007:ref:refs/heads/main`. It can push only the Java, Python, and ADOT collector ECR repositories and register/update the two ECS task services; `iam:PassRole` is limited to the application task roles and the ECS task service. It cannot manage Terraform.

`enable_budget_alert = true` creates 80% actual and 100% forecast notifications. It intentionally fails planning without a non-empty `budget_alert_email`; the recipient must be supplied only in ignored `terraform.tfvars` after operational approval.

## State bootstrap

The root configuration deliberately has no backend until state storage exists. Bootstrap it once from `infra/state`, which creates a versioned, encrypted, TLS-only and non-public S3 bucket. Then create an ignored `backend.hcl` from `backend.hcl.example` and migrate the root state:

```powershell
terraform -chdir=infra/state init
terraform -chdir=infra/state plan
# Apply only after the separate account/region/cost review.
terraform -chdir=infra init -migrate-state -backend-config=backend.hcl
```

The example uses S3 native lock files (`use_lockfile = true`), avoiding a separate DynamoDB locking table. Never commit a `.tfstate`, `backend.hcl`, or `terraform.tfvars`.

Before any apply, verify the authorized account and run:

```powershell
aws sts get-caller-identity
aws configure get region
terraform -chdir=infra fmt -check
terraform -chdir=infra init -backend=false -input=false
terraform -chdir=infra plan -var-file=terraform.tfvars
```

Review resource count, NAT/VPC Link/RDS recurring costs, and policy diffs. `rds_deletion_protection` is true by default. RDS generates and holds its password in the RDS-managed Secrets Manager secret; no secret belongs in `tfvars` or Git. `terraform apply` and teardown require separately recorded review.

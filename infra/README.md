# Terraform AWS — PoC

This provisions the approved PoC foundation in `us-east-2`: private network, RDS PostgreSQL, S3, SQS/DLQs, DynamoDB, ECR, Cognito, CloudWatch, IAM roles and an ECS cluster. NAT, ALB, VPC Link and API Gateway are opt-in to preserve the cost base. ECS task definitions and services are intentionally a later deployment increment, after immutable image publishing and CI/OIDC are operational.

Before any apply, verify the authorized account and run:

```powershell
aws sts get-caller-identity
aws configure get region
terraform -chdir=infra fmt -check
terraform -chdir=infra init -backend=false -input=false
terraform -chdir=infra plan -var-file=terraform.tfvars
```

Review resource count, NAT/VPC Link/RDS recurring costs, and policy diffs. `rds_deletion_protection` is true by default. RDS generates and holds its password in the RDS-managed Secrets Manager secret; no secret belongs in `tfvars` or Git. `terraform apply` and teardown require separately recorded review.

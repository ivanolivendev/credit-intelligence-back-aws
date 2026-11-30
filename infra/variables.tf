variable "aws_region" {
  type = string
  validation {
    condition     = var.aws_region == "us-east-2"
    error_message = "The approved PoC is pinned to us-east-2."
  }
}
variable "project_name" {
  type    = string
  default = "credit-intelligence"
}
variable "vpc_cidr" {
  type    = string
  default = "10.42.0.0/16"
}
variable "bedrock_model_arn" {
  type    = string
  default = ""
  validation {
    condition     = var.bedrock_model_arn == "" || can(regex("^arn:aws:bedrock:us-east-2:[0-9]{12}:inference-profile/us\\.amazon\\.nova-micro-v1:0$", var.bedrock_model_arn))
    error_message = "B06 currently allows only the active US Nova Micro inference profile in us-east-2."
  }
}
variable "rds_deletion_protection" {
  type    = bool
  default = true
}
variable "enable_nat_gateway" {
  type        = bool
  default     = false
  description = "Enables the hourly NAT only when an approved workload needs outbound Internet or AWS APIs without endpoints."
}
variable "enable_api_edge" {
  type        = bool
  default     = false
  description = "Enables the internal ALB, VPC Link and API Gateway only for a reviewed application deployment."
}
variable "frontend_allowed_origins" {
  type        = list(string)
  default     = ["http://localhost:3000", "http://localhost:4200"]
  description = "Exact browser origins allowed to call the API and upload PDFs directly to S3. Add the deployed frontend origin before enabling it."
  validation {
    condition     = length(var.frontend_allowed_origins) > 0 && alltrue([for origin in var.frontend_allowed_origins : can(regex("^https://[^/]+$", origin)) || can(regex("^http://localhost(:[0-9]+)?$", origin))])
    error_message = "Each origin must use HTTPS, except localhost development origins, and must not contain a path or wildcard."
  }
}
variable "cognito_callback_urls" {
  type        = list(string)
  default     = ["http://localhost:4200/auth/callback", "http://localhost:3000/auth/callback"]
  description = "Exact OAuth callback URLs for the SPA Authorization Code with PKCE flow."
  validation {
    condition     = length(var.cognito_callback_urls) > 0 && alltrue([for url in var.cognito_callback_urls : can(regex("^https://", url)) || can(regex("^http://localhost(:[0-9]+)?(/|$)", url))])
    error_message = "At least one absolute HTTP(S) callback URL is required. Use HTTPS outside local development."
  }
}
variable "cognito_logout_urls" {
  type        = list(string)
  default     = ["http://localhost:4200/", "http://localhost:3000/"]
  description = "Exact OAuth logout URLs for the SPA."
  validation {
    condition     = length(var.cognito_logout_urls) > 0 && alltrue([for url in var.cognito_logout_urls : can(regex("^https://", url)) || can(regex("^http://localhost(:[0-9]+)?(/|$)", url))])
    error_message = "At least one absolute HTTP(S) logout URL is required. Use HTTPS outside local development."
  }
}
variable "enable_private_aws_endpoints" {
  type        = bool
  default     = false
  description = "Creates charged interface endpoints for ECS private traffic. Keep false for the economical base."
}
variable "deploy_services" {
  type        = bool
  default     = false
  description = "Creates the fixed ECS services only after immutable image digests and an approved demonstration plan exist."
}
variable "java_image" {
  type        = string
  default     = ""
  description = "Immutable ECR Java image reference in repository@sha256:digest form when deploy_services is true."
}
variable "python_image" {
  type        = string
  default     = ""
  description = "Immutable ECR Python image reference in repository@sha256:digest form when deploy_services is true."
}
variable "enable_github_oidc" {
  type        = bool
  default     = false
  description = "Creates the GitHub Actions OIDC provider and the narrowly scoped application deployment role."
}
variable "enable_cloud_observability" {
  type        = bool
  default     = false
  description = "Creates AMP/AMG/X-Ray collection and adds an ADOT sidecar to the fixed ECS tasks; incurs usage-based charges."
}
variable "collector_image" {
  type        = string
  default     = ""
  description = "Immutable ADOT collector image reference in ECR, repository@sha256:digest form."
  validation {
    condition     = !var.enable_cloud_observability || can(regex("@sha256:[a-f0-9]{64}$", var.collector_image))
    error_message = "Cloud observability requires an immutable collector_image digest."
  }
}
variable "grafana_admin_user_id" {
  type        = string
  default     = ""
  description = "IAM Identity Center user ID assigned as the sole AMG workspace administrator. Keep this account-local value out of version control."
  validation {
    condition     = !var.enable_cloud_observability || length(trimspace(var.grafana_admin_user_id)) > 0
    error_message = "Cloud observability requires a Grafana administrator user ID from IAM Identity Center."
  }
}
variable "github_repository" {
  type        = string
  default     = "ivanolivendev/credit-intelligence-back-aws"
  description = "Repository allowed to assume the application deployment role from main."
  validation {
    condition     = can(regex("^[^/]+/[^/]+$", var.github_repository))
    error_message = "github_repository must use owner/repository form."
  }
}
variable "github_owner_id" {
  type        = string
  default     = "133616314"
  description = "Immutable GitHub owner ID used in the Actions OIDC subject claim."
}
variable "github_repository_id" {
  type        = string
  default     = "1474837007"
  description = "Immutable GitHub repository ID used in the Actions OIDC subject claim."
}
variable "enable_budget_alert" {
  type        = bool
  default     = false
  description = "Creates AWS Budget notifications only after an approved notification email is supplied."
}
variable "budget_alert_email" {
  type        = string
  default     = ""
  description = "Notification recipient. Supply only through ignored tfvars or CI configuration."
}
variable "monthly_budget_limit_usd" {
  type    = number
  default = 30
  validation {
    condition     = var.monthly_budget_limit_usd > 0
    error_message = "The monthly budget limit must be positive."
  }
}
variable "operation_ttl_seconds" {
  type        = number
  default     = 86400
  description = "Retention for completed worker idempotency records; ECS injects this value into the Python worker."
  validation {
    condition     = var.operation_ttl_seconds > 0
    error_message = "operation_ttl_seconds must be positive."
  }
}
variable "tags" {
  type    = map(string)
  default = {}
}

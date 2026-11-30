data "aws_availability_zones" "available" {
  state = "available"
}
data "aws_caller_identity" "current" {}
data "aws_prefix_list" "s3" {
  name = "com.amazonaws.${var.aws_region}.s3"
}
data "aws_prefix_list" "dynamodb" {
  name = "com.amazonaws.${var.aws_region}.dynamodb"
}

locals {
  azs         = slice(data.aws_availability_zones.available.names, 0, 2)
  name        = var.project_name
  bucket_name = "${var.project_name}-${data.aws_caller_identity.current.account_id}-${var.aws_region}-documents"
  tags = merge({
    Project     = var.project_name
    Environment = "poc"
    ManagedBy   = "terraform"
    DataClass   = "synthetic-only"
  }, var.tags)
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = "${local.name}-vpc" }
}
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
}
resource "aws_subnet" "public" {
  for_each          = toset(local.azs)
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, index(local.azs, each.value))
}
resource "aws_subnet" "private" {
  for_each          = toset(local.azs)
  vpc_id            = aws_vpc.this.id
  availability_zone = each.value
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, index(local.azs, each.value) + 10)
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}
resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}
resource "aws_eip" "nat" {
  count  = var.enable_nat_gateway ? 1 : 0
  domain = "vpc"
}
resource "aws_nat_gateway" "this" {
  count         = var.enable_nat_gateway ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = values(aws_subnet.public)[0].id
  depends_on    = [aws_internet_gateway.this]
}
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  dynamic "route" {
    for_each = var.enable_nat_gateway ? [1] : []
    content {
      cidr_block     = "0.0.0.0/0"
      nat_gateway_id = aws_nat_gateway.this[0].id
    }
  }
}
resource "aws_route_table_association" "private" {
  for_each       = aws_subnet.private
  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.aws_region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]
}
resource "aws_vpc_endpoint" "dynamodb" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.aws_region}.dynamodb"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]
}

resource "aws_security_group" "alb" {
  name_prefix = "${local.name}-alb-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
}
resource "aws_security_group" "api_vpc_link" {
  count       = var.enable_api_edge ? 1 : 0
  name_prefix = "${local.name}-vpc-link-"
  vpc_id      = aws_vpc.this.id
}
resource "aws_security_group" "task" {
  name_prefix = "${local.name}-task-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }
}
resource "aws_security_group" "rds" {
  name_prefix = "${local.name}-rds-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.task.id]
  }
}
resource "aws_security_group" "aws_endpoints" {
  count       = var.enable_private_aws_endpoints ? 1 : 0
  name_prefix = "${local.name}-endpoints-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.task.id]
  }
}
resource "aws_vpc_security_group_egress_rule" "alb_to_java" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.task.id
  from_port                    = 8080
  to_port                      = 8080
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "vpc_link_to_alb" {
  count                        = var.enable_api_edge ? 1 : 0
  security_group_id            = aws_security_group.api_vpc_link[0].id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 8080
  to_port                      = 8080
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "task_to_rds" {
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = aws_security_group.rds.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "task_to_s3" {
  security_group_id = aws_security_group.task.id
  prefix_list_id    = data.aws_prefix_list.s3.id
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "task_to_dynamodb" {
  security_group_id = aws_security_group.task.id
  prefix_list_id    = data.aws_prefix_list.dynamodb.id
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "task_to_https_via_nat" {
  count             = var.enable_nat_gateway ? 1 : 0
  security_group_id = aws_security_group.task.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "task_to_interface_endpoints" {
  count                        = var.enable_private_aws_endpoints ? 1 : 0
  security_group_id            = aws_security_group.task.id
  referenced_security_group_id = aws_security_group.aws_endpoints[0].id
  from_port                    = 443
  to_port                      = 443
  ip_protocol                  = "tcp"
}
resource "aws_vpc_endpoint" "aws_services" {
  for_each            = var.enable_private_aws_endpoints ? toset(["ecr.api", "ecr.dkr", "logs", "secretsmanager", "sqs"]) : toset([])
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.aws_region}.${each.value}"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  subnet_ids          = values(aws_subnet.private)[*].id
  security_group_ids  = [aws_security_group.aws_endpoints[0].id]
}

resource "aws_s3_bucket" "documents" {
  bucket = local.bucket_name
}
resource "aws_s3_bucket_cors_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id
  cors_rule {
    allowed_methods = ["PUT"]
    allowed_origins = var.frontend_allowed_origins
    allowed_headers = ["content-type", "x-amz-*"]
    expose_headers  = ["etag"]
    max_age_seconds = 600
  }
}
resource "aws_s3_bucket_public_access_block" "documents" {
  bucket                  = aws_s3_bucket.documents.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "documents" {
  bucket = aws_s3_bucket.documents.id
  versioning_configuration {
    status = "Enabled"
  }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
resource "aws_s3_bucket_lifecycle_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id
  rule {
    id     = "limit-synthetic-document-storage"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
    noncurrent_version_expiration {
      noncurrent_days = 14
    }
  }
}
data "aws_iam_policy_document" "documents_tls" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [aws_s3_bucket.documents.arn, "${aws_s3_bucket.documents.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}
resource "aws_s3_bucket_policy" "documents_tls" {
  bucket = aws_s3_bucket.documents.id
  policy = data.aws_iam_policy_document.documents_tls.json
}
resource "aws_sqs_queue" "requests_dlq" {
  name                    = "${local.name}-requests-dlq"
  sqs_managed_sse_enabled = true
}
resource "aws_sqs_queue" "results_dlq" {
  name                    = "${local.name}-results-dlq"
  sqs_managed_sse_enabled = true
}
resource "aws_sqs_queue" "requests" {
  name                       = "${local.name}-requests"
  visibility_timeout_seconds = 120
  sqs_managed_sse_enabled    = true
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.requests_dlq.arn
    maxReceiveCount     = 3
  })
}
resource "aws_sqs_queue" "results" {
  name                       = "${local.name}-results"
  visibility_timeout_seconds = 120
  sqs_managed_sse_enabled    = true
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.results_dlq.arn
    maxReceiveCount     = 3
  })
}
resource "aws_dynamodb_table" "operations" {
  name         = "${local.name}-operations"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "operationRevision"
  attribute {
    name = "operationRevision"
    type = "S"
  }
  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }
  server_side_encryption {
    enabled = true
  }
}

resource "aws_db_subnet_group" "postgres" {
  name       = "${local.name}-postgres"
  subnet_ids = values(aws_subnet.private)[*].id
}
resource "aws_db_instance" "postgres" {
  identifier                  = "${local.name}-postgres"
  engine                      = "postgres"
  engine_version              = "16"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  max_allocated_storage       = 30
  db_name                     = "credit"
  username                    = "creditapp"
  manage_master_user_password = true
  storage_encrypted           = true
  publicly_accessible         = false
  # The target account is currently on AWS Free Tier, which permits one day.
  # Point-in-time backup stays enabled while remaining deployable in that plan.
  backup_retention_period   = 1
  deletion_protection       = var.rds_deletion_protection
  skip_final_snapshot       = false
  final_snapshot_identifier = "${local.name}-final"
  db_subnet_group_name      = aws_db_subnet_group.postgres.name
  vpc_security_group_ids    = [aws_security_group.rds.id]
  copy_tags_to_snapshot     = true
}

resource "aws_ecr_repository" "java" {
  name                 = "${local.name}-java"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
}
resource "aws_ecr_repository" "python" {
  name                 = "${local.name}-python"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
}
resource "aws_ecr_repository" "collector" {
  name                 = "${local.name}-otel-collector"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration {
    scan_on_push = true
  }
}
resource "aws_ecr_lifecycle_policy" "collector" {
  repository = aws_ecr_repository.collector.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the most recent twenty-five immutable collector builds for rollback"
      selection = {
        tagStatus     = "tagged"
        tagPrefixList = ["sha-"]
        countType     = "imageCountMoreThan"
        countNumber   = 25
      }
      action = { type = "expire" }
    }]
  })
}
resource "aws_cloudwatch_log_group" "java" {
  name              = "/ecs/${local.name}/java"
  retention_in_days = 14
}
resource "aws_cloudwatch_log_group" "python" {
  name              = "/ecs/${local.name}/python"
  retention_in_days = 14
}

data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "task_execution" {
  name               = "${local.name}-ecs-task-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}
resource "aws_iam_role_policy_attachment" "task_execution" {
  role       = aws_iam_role.task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
data "aws_iam_policy_document" "task_execution_secrets" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_db_instance.postgres.master_user_secret[0].secret_arn]
  }
}
resource "aws_iam_role_policy" "task_execution_secrets" {
  name   = "read-rds-generated-secret"
  role   = aws_iam_role.task_execution.id
  policy = data.aws_iam_policy_document.task_execution_secrets.json
}
resource "aws_iam_role" "java_task" {
  name               = "${local.name}-ecs-java-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}
resource "aws_iam_role" "python_task" {
  name               = "${local.name}-ecs-python-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}
data "aws_iam_policy_document" "java_task" {
  statement {
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.documents.arn}/proposals/*"]
  }
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.documents.arn]
  }
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.requests.arn]
  }
  statement {
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [aws_sqs_queue.results.arn]
  }
  dynamic "statement" {
    for_each = var.enable_cloud_observability ? [1] : []
    content {
      actions   = ["aps:RemoteWrite"]
      resources = [aws_prometheus_workspace.metrics[0].arn]
    }
  }
  dynamic "statement" {
    for_each = var.enable_cloud_observability ? [1] : []
    content {
      actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
      resources = ["*"]
    }
  }
}
resource "aws_iam_role_policy" "java_task" {
  name   = "application-access"
  role   = aws_iam_role.java_task.id
  policy = data.aws_iam_policy_document.java_task.json
}
data "aws_iam_policy_document" "python_task" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.documents.arn}/proposals/*"]
  }
  statement {
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:ChangeMessageVisibility"]
    resources = [aws_sqs_queue.requests.arn]
  }
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.results.arn]
  }
  statement {
    actions   = ["dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.operations.arn]
  }
  dynamic "statement" {
    for_each = var.bedrock_model_arn == "" ? [] : [var.bedrock_model_arn]
    content {
      actions   = ["bedrock:InvokeModel"]
      resources = [statement.value]
    }
  }
  dynamic "statement" {
    for_each = var.bedrock_model_arn == "" ? [] : [var.bedrock_model_arn]
    content {
      actions = ["bedrock:InvokeModel"]
      resources = [
        for region in ["us-east-1", "us-east-2", "us-west-2"] :
        "arn:aws:bedrock:${region}::foundation-model/amazon.nova-micro-v1:0"
      ]
      condition {
        test     = "ArnEquals"
        variable = "bedrock:InferenceProfileArn"
        values   = [statement.value]
      }
    }
  }
  dynamic "statement" {
    for_each = var.enable_cloud_observability ? [1] : []
    content {
      actions   = ["aps:RemoteWrite"]
      resources = [aws_prometheus_workspace.metrics[0].arn]
    }
  }
  dynamic "statement" {
    for_each = var.enable_cloud_observability ? [1] : []
    content {
      actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
      resources = ["*"]
    }
  }
}
resource "aws_iam_role_policy" "python_task" {
  name   = "application-access"
  role   = aws_iam_role.python_task.id
  policy = data.aws_iam_policy_document.python_task.json
}

resource "aws_prometheus_workspace" "metrics" {
  count = var.enable_cloud_observability ? 1 : 0
  alias = "${local.name}-poc"
  tags  = local.tags
}
resource "aws_cloudwatch_log_group" "collector" {
  count             = var.enable_cloud_observability ? 1 : 0
  name              = "/ecs/${local.name}/adot"
  retention_in_days = 7
}
data "aws_iam_policy_document" "grafana_assume" {
  count = var.enable_cloud_observability ? 1 : 0
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["grafana.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:grafana:${var.aws_region}:${data.aws_caller_identity.current.account_id}:workspace/*"]
    }
  }
}
resource "aws_iam_role" "grafana" {
  count              = var.enable_cloud_observability ? 1 : 0
  name               = "${local.name}-grafana-read"
  assume_role_policy = data.aws_iam_policy_document.grafana_assume[0].json
}
data "aws_iam_policy_document" "grafana_read" {
  count = var.enable_cloud_observability ? 1 : 0
  statement {
    actions = [
      "aps:DescribeWorkspace", "aps:GetLabels", "aps:GetMetricMetadata", "aps:GetSeries", "aps:QueryMetrics",
    ]
    resources = [aws_prometheus_workspace.metrics[0].arn]
  }
  statement {
    actions = [
      "xray:BatchGetTraces", "xray:GetServiceGraph", "xray:GetTimeSeriesServiceStatistics", "xray:GetTraceSummaries",
    ]
    resources = ["*"]
  }
}
resource "aws_iam_role_policy" "grafana_read" {
  count  = var.enable_cloud_observability ? 1 : 0
  name   = "read-poc-telemetry"
  role   = aws_iam_role.grafana[0].id
  policy = data.aws_iam_policy_document.grafana_read[0].json
}
resource "aws_grafana_workspace" "observability" {
  count                    = var.enable_cloud_observability ? 1 : 0
  name                     = "${local.name}-poc"
  account_access_type      = "CURRENT_ACCOUNT"
  authentication_providers = ["AWS_SSO"]
  permission_type          = "CUSTOMER_MANAGED"
  role_arn                 = aws_iam_role.grafana[0].arn
  data_sources             = ["PROMETHEUS", "XRAY"]
  tags                     = local.tags
}
resource "aws_grafana_role_association" "admin" {
  count        = var.enable_cloud_observability ? 1 : 0
  workspace_id = aws_grafana_workspace.observability[0].id
  role         = "ADMIN"
  user_ids     = [var.grafana_admin_user_id]
}

data "aws_iam_policy_document" "github_actions_assume" {
  count = var.enable_github_oidc ? 1 : 0
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${split("/", var.github_repository)[0]}@${var.github_owner_id}/${split("/", var.github_repository)[1]}@${var.github_repository_id}:ref:refs/heads/main"
      ]
    }
  }
}
resource "aws_iam_openid_connect_provider" "github" {
  count           = var.enable_github_oidc ? 1 : 0
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]
}
resource "aws_iam_role" "github_deploy" {
  count              = var.enable_github_oidc ? 1 : 0
  name               = "${local.name}-github-deploy"
  assume_role_policy = data.aws_iam_policy_document.github_actions_assume[0].json
}
data "aws_iam_policy_document" "github_deploy" {
  count = var.enable_github_oidc ? 1 : 0
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions = [
      "ecr-public:GetAuthorizationToken",
      "sts:GetServiceBearerToken",
    ]
    resources = ["*"]
  }
  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:DescribeImages",
      "ecr:CompleteLayerUpload",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [aws_ecr_repository.java.arn, aws_ecr_repository.python.arn, aws_ecr_repository.collector.arn]
  }
  statement {
    actions   = ["ecs:DescribeServices", "ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition"]
    resources = ["*"]
  }
  statement {
    actions = ["ecs:UpdateService"]
    resources = [
      "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:service/${aws_ecs_cluster.this.name}/${local.name}-java",
      "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:service/${aws_ecs_cluster.this.name}/${local.name}-python",
    ]
  }
  statement {
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.task_execution.arn, aws_iam_role.java_task.arn, aws_iam_role.python_task.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}
resource "aws_iam_role_policy" "github_deploy" {
  count  = var.enable_github_oidc ? 1 : 0
  name   = "application-image-and-ecs-deploy"
  role   = aws_iam_role.github_deploy[0].id
  policy = data.aws_iam_policy_document.github_deploy[0].json
}

resource "aws_ecs_cluster" "this" {
  name = "${local.name}-cluster"
}
locals {
  java_container = {
    name         = "java"
    image        = var.java_image
    essential    = true
    dependsOn    = var.enable_cloud_observability ? [{ containerName = "adot-collector", condition = "START" }] : []
    portMappings = [{ containerPort = 8080, hostPort = 8080, protocol = "tcp" }]
    environment = concat([
      { name = "AWS_REGION", value = var.aws_region },
      { name = "APP_S3_BUCKET", value = aws_s3_bucket.documents.id },
      { name = "APP_CORS_ALLOWED_ORIGINS", value = join(",", var.frontend_allowed_origins) },
      { name = "APP_SECURITY_ENABLED", value = "true" },
      { name = "APP_SECURITY_ISSUER", value = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.analysts.id}" },
      { name = "APP_SECURITY_AUDIENCE", value = aws_cognito_user_pool_client.api.id },
      { name = "DATABASE_URL", value = "jdbc:postgresql://${aws_db_instance.postgres.address}:${aws_db_instance.postgres.port}/${aws_db_instance.postgres.db_name}" },
      { name = "APP_SQS_REQUESTS_URL", value = aws_sqs_queue.requests.url },
      { name = "APP_SQS_RESULTS_URL", value = aws_sqs_queue.results.url },
      ], var.enable_cloud_observability ? [
      { name = "JAVA_TOOL_OPTIONS", value = "-javaagent:/opt/aws-otel-javaagent.jar" },
      { name = "OTEL_SERVICE_NAME", value = "credit-core" },
      { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = "http://127.0.0.1:4317" },
      { name = "OTEL_EXPORTER_OTLP_PROTOCOL", value = "grpc" },
      { name = "OTEL_TRACES_SAMPLER", value = "parentbased_traceidratio" },
      { name = "OTEL_TRACES_SAMPLER_ARG", value = "0.01" },
      { name = "OTEL_PROPAGATORS", value = "tracecontext,xray" },
      { name = "OTEL_INSTRUMENTATION_AWS_SDK_EXPERIMENTAL_USE_PROPAGATOR_FOR_MESSAGING", value = "true" },
      { name = "OTEL_METRICS_EXPORTER", value = "none" },
      { name = "OTEL_LOGS_EXPORTER", value = "none" },
      { name = "OTEL_INSTRUMENTATION_MESSAGING_EXPERIMENTAL_CAPTURE_MESSAGE_CONTENT", value = "false" },
      { name = "OTEL_RESOURCE_ATTRIBUTES", value = "service.namespace=credit-intelligence,deployment.environment=poc" },
    ] : [])
    secrets = [
      { name = "DATABASE_USER", valueFrom = "${aws_db_instance.postgres.master_user_secret[0].secret_arn}:username::" },
      { name = "DATABASE_PASSWORD", valueFrom = "${aws_db_instance.postgres.master_user_secret[0].secret_arn}:password::" },
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.java.name
        awslogs-region        = var.aws_region
        awslogs-stream-prefix = "ecs"
      }
    }
  }
  python_container = {
    name      = "python-worker"
    image     = var.python_image
    essential = true
    dependsOn = var.enable_cloud_observability ? [{ containerName = "adot-collector", condition = "START" }] : []
    command   = ["python", "-m", "intelligence.aws_runtime"]
    environment = concat([
      { name = "AWS_REGION", value = var.aws_region },
      { name = "APP_S3_BUCKET", value = aws_s3_bucket.documents.id },
      { name = "APP_SQS_REQUESTS_URL", value = aws_sqs_queue.requests.url },
      { name = "APP_SQS_RESULTS_URL", value = aws_sqs_queue.results.url },
      { name = "APP_DYNAMODB_TABLE", value = aws_dynamodb_table.operations.name },
      { name = "APP_OPERATION_TTL_SECONDS", value = tostring(var.operation_ttl_seconds) },
      { name = "APP_BEDROCK_MODEL_ID", value = var.bedrock_model_arn },
      { name = "APP_METRICS_PORT", value = "9464" },
      ], var.enable_cloud_observability ? [
      { name = "OTEL_SERVICE_NAME", value = "intelligence-worker" },
      { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = "http://127.0.0.1:4317" },
      { name = "OTEL_EXPORTER_OTLP_PROTOCOL", value = "grpc" },
      { name = "OTEL_TRACES_EXPORTER", value = "otlp" },
      { name = "OTEL_TRACES_SAMPLER", value = "always_on" },
      { name = "OTEL_PROPAGATORS", value = "tracecontext,xray" },
      { name = "OTEL_METRICS_EXPORTER", value = "none" },
      { name = "OTEL_LOGS_EXPORTER", value = "none" },
      { name = "OTEL_INSTRUMENTATION_MESSAGING_EXPERIMENTAL_CAPTURE_MESSAGE_CONTENT", value = "false" },
      { name = "OTEL_RESOURCE_ATTRIBUTES", value = "service.namespace=credit-intelligence,deployment.environment=poc" },
    ] : [])
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.python.name
        awslogs-region        = var.aws_region
        awslogs-stream-prefix = "ecs"
      }
    }
  }
  collector_container = {
    name      = "adot-collector"
    image     = var.collector_image
    essential = false
    cpu       = 64
    memory    = 192
    environment = [
      { name = "AWS_REGION", value = var.aws_region },
      { name = "AMP_REMOTE_WRITE_ENDPOINT", value = "${trimsuffix(try(aws_prometheus_workspace.metrics[0].prometheus_endpoint, ""), "/")}/api/v1/remote_write" },
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = try(aws_cloudwatch_log_group.collector[0].name, "")
        awslogs-region        = var.aws_region
        awslogs-stream-prefix = "ecs"
      }
    }
  }
  java_containers = concat(
    [merge(local.java_container, var.enable_cloud_observability ? { cpu = 448, memory = 768 } : {})],
    var.enable_cloud_observability ? [local.collector_container] : [],
  )
  python_containers = concat(
    [merge(local.python_container, var.enable_cloud_observability ? { cpu = 448, memory = 768 } : {})],
    var.enable_cloud_observability ? [local.collector_container] : [],
  )
}
resource "aws_ecs_task_definition" "java" {
  count                    = var.deploy_services ? 1 : 0
  family                   = "${local.name}-java"
  skip_destroy             = true
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.enable_cloud_observability ? "512" : "256"
  memory                   = var.enable_cloud_observability ? "1024" : "512"
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.java_task.arn
  container_definitions    = jsonencode(local.java_containers)
  depends_on               = [aws_ecr_repository.collector]
  lifecycle {
    precondition {
      condition     = can(regex("@sha256:[a-f0-9]{64}$", var.java_image))
      error_message = "deploy_services requires java_image pinned to an immutable sha256 digest."
    }
    precondition {
      condition     = !var.enable_cloud_observability || can(regex("@sha256:[a-f0-9]{64}$", var.collector_image))
      error_message = "Cloud observability requires an immutable collector image digest."
    }
  }
}
resource "aws_ecs_task_definition" "python" {
  count                    = var.deploy_services ? 1 : 0
  family                   = "${local.name}-python"
  skip_destroy             = true
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.enable_cloud_observability ? "512" : "256"
  memory                   = var.enable_cloud_observability ? "1024" : "512"
  execution_role_arn       = aws_iam_role.task_execution.arn
  task_role_arn            = aws_iam_role.python_task.arn
  container_definitions    = jsonencode(local.python_containers)
  depends_on               = [aws_ecr_repository.collector]
  lifecycle {
    precondition {
      condition     = can(regex("@sha256:[a-f0-9]{64}$", var.python_image))
      error_message = "deploy_services requires python_image pinned to an immutable sha256 digest."
    }
    precondition {
      condition     = !var.enable_cloud_observability || can(regex("@sha256:[a-f0-9]{64}$", var.collector_image))
      error_message = "Cloud observability requires an immutable collector image digest."
    }
  }
}
resource "aws_ecs_service" "java" {
  count                             = var.deploy_services ? 1 : 0
  name                              = "${local.name}-java"
  cluster                           = aws_ecs_cluster.this.id
  task_definition                   = aws_ecs_task_definition.java[0].arn
  desired_count                     = 1
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 180
  network_configuration {
    subnets          = values(aws_subnet.private)[*].id
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = false
  }
  dynamic "load_balancer" {
    for_each = var.enable_api_edge ? [1] : []
    content {
      target_group_arn = aws_lb_target_group.java[0].arn
      container_name   = local.java_container.name
      container_port   = 8080
    }
  }
  lifecycle {
    ignore_changes = [task_definition]
    precondition {
      condition     = var.enable_nat_gateway || var.enable_private_aws_endpoints
      error_message = "ECS services require NAT or the approved private AWS endpoints for image pull, logs, queues and secrets."
    }
    precondition {
      condition     = !var.enable_cloud_observability || var.enable_nat_gateway
      error_message = "Cloud observability exporters require NAT; the private endpoint set does not include AMP or X-Ray."
    }
  }
}
resource "aws_ecs_service" "python" {
  count           = var.deploy_services ? 1 : 0
  name            = "${local.name}-python"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.python[0].arn
  desired_count   = 1
  launch_type     = "FARGATE"
  network_configuration {
    subnets          = values(aws_subnet.private)[*].id
    security_groups  = [aws_security_group.task.id]
    assign_public_ip = false
  }
  lifecycle {
    ignore_changes = [task_definition]
    precondition {
      condition     = var.enable_nat_gateway || var.enable_private_aws_endpoints
      error_message = "ECS services require NAT or the approved private AWS endpoints for image pull, logs, queues and secrets."
    }
    precondition {
      condition     = !var.enable_cloud_observability || var.enable_nat_gateway
      error_message = "Cloud observability exporters require NAT; the private endpoint set does not include AMP or X-Ray."
    }
  }
}
resource "aws_lb" "java" {
  count              = var.enable_api_edge ? 1 : 0
  name               = "${local.name}-internal"
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = values(aws_subnet.private)[*].id
}
resource "aws_lb_target_group" "java" {
  count       = var.enable_api_edge ? 1 : 0
  name        = "${local.name}-java"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.this.id
  health_check {
    path    = "/actuator/health"
    matcher = "200"
  }
}
resource "aws_lb_listener" "java" {
  count             = var.enable_api_edge ? 1 : 0
  load_balancer_arn = aws_lb.java[0].arn
  port              = 8080
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.java[0].arn
  }
}
resource "aws_lb_listener_rule" "block_public_metrics" {
  count        = var.enable_api_edge ? 1 : 0
  listener_arn = aws_lb_listener.java[0].arn
  priority     = 1

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not found"
      status_code  = "404"
    }
  }

  condition {
    path_pattern {
      values = ["/actuator/prometheus", "/metrics"]
    }
  }
}
resource "aws_apigatewayv2_vpc_link" "java" {
  count              = var.enable_api_edge ? 1 : 0
  name               = "${local.name}-java"
  subnet_ids         = values(aws_subnet.private)[*].id
  security_group_ids = [aws_security_group.api_vpc_link[0].id]
}
resource "aws_apigatewayv2_api" "http" {
  count         = var.enable_api_edge ? 1 : 0
  name          = "${local.name}-api"
  protocol_type = "HTTP"
  cors_configuration {
    allow_origins  = var.frontend_allowed_origins
    allow_methods  = ["GET", "POST", "OPTIONS"]
    allow_headers  = ["authorization", "content-type", "x-correlation-id"]
    expose_headers = ["x-correlation-id"]
    max_age        = 600
  }
  lifecycle {
    precondition {
      condition     = var.deploy_services
      error_message = "enable_api_edge requires deploy_services so the private ALB has a Java target."
    }
  }
}
resource "aws_apigatewayv2_integration" "java" {
  count                  = var.enable_api_edge ? 1 : 0
  api_id                 = aws_apigatewayv2_api.http[0].id
  integration_type       = "HTTP_PROXY"
  integration_uri        = aws_lb_listener.java[0].arn
  integration_method     = "ANY"
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.java[0].id
  payload_format_version = "1.0"
}
resource "aws_apigatewayv2_route" "proxy" {
  count     = var.enable_api_edge ? 1 : 0
  api_id    = aws_apigatewayv2_api.http[0].id
  route_key = "ANY /{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.java[0].id}"
}
resource "aws_apigatewayv2_stage" "default" {
  count       = var.enable_api_edge ? 1 : 0
  api_id      = aws_apigatewayv2_api.http[0].id
  name        = "$default"
  auto_deploy = true
}
resource "aws_cognito_user_pool" "analysts" {
  name                     = "${local.name}-analysts"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]
}
resource "aws_cognito_user_pool_client" "api" {
  name                                 = "${local.name}-api"
  user_pool_id                         = aws_cognito_user_pool.analysts.id
  generate_secret                      = false
  explicit_auth_flows                  = ["ALLOW_USER_SRP_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  callback_urls                        = var.cognito_callback_urls
  logout_urls                          = var.cognito_logout_urls
  supported_identity_providers         = ["COGNITO"]
}
resource "aws_cognito_user_pool_domain" "hosted_ui" {
  domain       = "${local.name}-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
  user_pool_id = aws_cognito_user_pool.analysts.id
}
resource "aws_cognito_user_group" "analyst" {
  user_pool_id = aws_cognito_user_pool.analysts.id
  name         = "analyst"
}
resource "aws_cognito_user_group" "admin" {
  user_pool_id = aws_cognito_user_pool.analysts.id
  name         = "admin"
}

resource "aws_budgets_budget" "monthly" {
  count        = var.enable_budget_alert ? 1 : 0
  name         = "${local.name}-monthly-poc-limit"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_alert_email]
  }
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_alert_email]
  }
  lifecycle {
    precondition {
      condition     = length(trimspace(var.budget_alert_email)) > 3
      error_message = "enable_budget_alert requires an approved budget_alert_email in ignored tfvars."
    }
  }
}

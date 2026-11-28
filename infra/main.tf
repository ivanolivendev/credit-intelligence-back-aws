data "aws_availability_zones" "available" {
  state = "available"
}
data "aws_caller_identity" "current" {}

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

resource "aws_security_group" "alb" {
  name_prefix = "${local.name}-alb-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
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
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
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

resource "aws_s3_bucket" "documents" {
  bucket = local.bucket_name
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
  backup_retention_period     = 7
  deletion_protection         = var.rds_deletion_protection
  skip_final_snapshot         = false
  final_snapshot_identifier   = "${local.name}-final"
  db_subnet_group_name        = aws_db_subnet_group.postgres.name
  vpc_security_group_ids      = [aws_security_group.rds.id]
  copy_tags_to_snapshot       = true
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
}
resource "aws_iam_role_policy" "python_task" {
  name   = "application-access"
  role   = aws_iam_role.python_task.id
  policy = data.aws_iam_policy_document.python_task.json
}

resource "aws_ecs_cluster" "this" {
  name = "${local.name}-cluster"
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
resource "aws_apigatewayv2_vpc_link" "java" {
  count              = var.enable_api_edge ? 1 : 0
  name               = "${local.name}-java"
  subnet_ids         = values(aws_subnet.private)[*].id
  security_group_ids = [aws_security_group.alb.id]
}
resource "aws_apigatewayv2_api" "http" {
  count         = var.enable_api_edge ? 1 : 0
  name          = "${local.name}-api"
  protocol_type = "HTTP"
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
  name                = "${local.name}-api"
  user_pool_id        = aws_cognito_user_pool.analysts.id
  generate_secret     = false
  explicit_auth_flows = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
}
resource "aws_cognito_user_group" "analyst" {
  user_pool_id = aws_cognito_user_pool.analysts.id
  name         = "analyst"
}
resource "aws_cognito_user_group" "admin" {
  user_pool_id = aws_cognito_user_pool.analysts.id
  name         = "admin"
}

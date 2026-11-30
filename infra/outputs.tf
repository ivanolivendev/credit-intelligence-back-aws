output "account_id" { value = data.aws_caller_identity.current.account_id }
output "api_url" { value = var.enable_api_edge ? aws_apigatewayv2_api.http[0].api_endpoint : null }
output "cognito_hosted_ui_url" { value = "https://${aws_cognito_user_pool_domain.hosted_ui.domain}.auth.${var.aws_region}.amazoncognito.com" }
output "documents_bucket" { value = aws_s3_bucket.documents.id }
output "java_repository_url" { value = aws_ecr_repository.java.repository_url }
output "python_repository_url" { value = aws_ecr_repository.python.repository_url }
output "github_deploy_role_arn" {
  value = var.enable_github_oidc ? aws_iam_role.github_deploy[0].arn : null
}
output "otel_collector_repository_url" { value = aws_ecr_repository.collector.repository_url }
output "amp_workspace_id" { value = var.enable_cloud_observability ? aws_prometheus_workspace.metrics[0].id : null }
output "amp_remote_write_endpoint" { value = var.enable_cloud_observability ? "${trimsuffix(aws_prometheus_workspace.metrics[0].prometheus_endpoint, "/")}/api/v1/remote_write" : null }
output "grafana_workspace_id" { value = var.enable_cloud_observability ? aws_grafana_workspace.observability[0].id : null }
output "grafana_workspace_endpoint" { value = var.enable_cloud_observability ? aws_grafana_workspace.observability[0].endpoint : null }

output "account_id" { value = data.aws_caller_identity.current.account_id }
output "api_url" { value = var.enable_api_edge ? aws_apigatewayv2_api.http[0].api_endpoint : null }
output "documents_bucket" { value = aws_s3_bucket.documents.id }
output "java_repository_url" { value = aws_ecr_repository.java.repository_url }
output "python_repository_url" { value = aws_ecr_repository.python.repository_url }
output "github_deploy_role_arn" {
  value = var.enable_github_oidc ? aws_iam_role.github_deploy[0].arn : null
}

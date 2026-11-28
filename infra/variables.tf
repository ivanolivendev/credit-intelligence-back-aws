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
variable "tags" {
  type    = map(string)
  default = {}
}

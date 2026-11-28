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

# A bucket for application reports, with two roles:
#   the report job writes under reports/
#   the dashboard reads under reports/
#
# This example is checked with `terraform validate` only. It was never applied.

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

variable "region" {
  description = "Region to create the bucket in."
  type        = string
  default     = "eu-west-1"
}

variable "bucket_name" {
  description = "Name of the bucket. Bucket names are unique across all AWS accounts."
  type        = string
  default     = "example-app-reports-change-me"
}

# Two roles to attach the policies to. In a real setup these would already
# exist, as the task role of a job and of a service.
data "aws_iam_policy_document" "assume_by_ecs_tasks" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "report_job" {
  name               = "example-report-job"
  assume_role_policy = data.aws_iam_policy_document.assume_by_ecs_tasks.json
}

resource "aws_iam_role" "dashboard" {
  name               = "example-dashboard"
  assume_role_policy = data.aws_iam_policy_document.assume_by_ecs_tasks.json
}

module "bucket" {
  source = "../.."

  bucket_name = var.bucket_name

  # Reports are read a lot for a month, then rarely, and are useless after two years.
  transition_to_ia_days              = 30
  expiration_days                    = 730
  noncurrent_version_expiration_days = 30

  tags = {
    app = "reports"
    env = "example"
  }
}

module "writer" {
  source = "../../modules/access"

  policy_name = "example-reports-write"
  bucket_name = module.bucket.bucket_name
  access      = "write"
  prefixes    = ["reports/"]
  kms_key_arn = module.bucket.kms_key_arn
  role_names  = [aws_iam_role.report_job.name]
}

module "reader" {
  source = "../../modules/access"

  policy_name = "example-reports-read"
  bucket_name = module.bucket.bucket_name
  access      = "read"
  prefixes    = ["reports/"]
  kms_key_arn = module.bucket.kms_key_arn
  role_names  = [aws_iam_role.dashboard.name]
}

output "bucket_name" {
  description = "Name of the bucket."
  value       = module.bucket.bucket_name
}

output "encryption" {
  description = "Encryption at rest in use."
  value       = module.bucket.encryption
}

output "writer_policy" {
  description = "What the report job may do."
  value       = module.writer.policy_json
}

output "reader_policy" {
  description = "What the dashboard may do."
  value       = module.reader.policy_json
}

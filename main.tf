# A private S3 bucket: no public access, no ACLs, encryption at rest,
# TLS only, versioning and lifecycle rules.

data "aws_partition" "current" {}

locals {
  # Built from the name, not read from the bucket resource, so the policy is
  # fully known at plan time and can be reviewed and tested before any apply.
  bucket_arn = "arn:${data.aws_partition.current.partition}:s3:::${var.bucket_name}"
  use_kms    = var.kms_key_arn != null

  # One place for the algorithm: the encryption rule and the output both read it.
  sse_algorithm = local.use_kms ? "aws:kms" : "AES256"

  # Old versions only exist on a versioned bucket, so the rule is dropped when versioning is off.
  noncurrent_days = var.versioning_enabled ? var.noncurrent_version_expiration_days : null
}

resource "aws_s3_bucket" "this" {
  bucket        = var.bucket_name
  force_destroy = var.force_destroy
  tags          = var.tags
}

# All four switches on. Public ACLs and public policies are refused, and
# ignored if some already exist.
resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Turns ACLs off. Access is decided by policies only, and the bucket owner
# owns every object, whoever uploaded it.
resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    # A bucket that was versioned once can only be suspended, not unversioned.
    status = var.versioning_enabled ? "Enabled" : "Suspended"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = local.sse_algorithm
      kms_master_key_id = var.kms_key_arn
    }
    # With a KMS key, a bucket key cuts the number of calls to KMS, and their cost.
    bucket_key_enabled = local.use_kms
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  # Rules on old versions need versioning to be configured first.
  depends_on = [aws_s3_bucket_versioning.this]

  rule {
    id     = "default"
    status = "Enabled"

    filter {} # the whole bucket

    abort_incomplete_multipart_upload {
      days_after_initiation = var.abort_incomplete_multipart_days
    }

    dynamic "transition" {
      for_each = var.transition_to_ia_days == null ? [] : [var.transition_to_ia_days]
      content {
        days          = transition.value
        storage_class = "STANDARD_IA"
      }
    }

    dynamic "expiration" {
      for_each = var.expiration_days == null ? [] : [var.expiration_days]
      content {
        days = expiration.value
      }
    }

    dynamic "noncurrent_version_expiration" {
      for_each = local.noncurrent_days == null ? [] : [local.noncurrent_days]
      content {
        noncurrent_days = noncurrent_version_expiration.value
      }
    }
  }

  lifecycle {
    # A validation block can only look at its own variable (before Terraform 1.9),
    # so the rule that links two variables lives here.
    precondition {
      condition     = try(var.expiration_days > var.transition_to_ia_days, true)
      error_message = "expiration_days must be greater than transition_to_ia_days. Objects cannot be moved after they are deleted."
    }
  }
}

# The only statement is a Deny. It gives access to nobody: access comes from
# IAM policies, see modules/access.
resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id

  # Avoids a race with the public access block when both are created together.
  depends_on = [aws_s3_bucket_public_access_block.this]

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyRequestsWithoutTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      }
    ]
  })
}

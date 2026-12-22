# An IAM policy that gives one kind of access to one bucket, optionally to
# some prefixes only, and attaches it to roles.

data "aws_partition" "current" {}

locals {
  bucket_arn = "arn:${data.aws_partition.current.partition}:s3:::${var.bucket_name}"
  can_read   = contains(["read", "read_write"], var.access)
  can_write  = contains(["write", "read_write"], var.access)
  whole      = length(var.prefixes) == 0

  object_arns = local.whole ? ["${local.bucket_arn}/*"] : [for p in var.prefixes : "${local.bucket_arn}/${p}*"]

  # Every statement that could be in the policy. The ones that do not apply
  # are filtered out below, and so is a null Condition.
  candidates = [
    {
      # Listing is an action on the bucket, not on objects. With prefixes,
      # the condition limits which keys can be listed.
      enabled   = local.can_read
      Sid       = "ListBucket"
      Effect    = "Allow"
      Action    = ["s3:ListBucket"]
      Resource  = [local.bucket_arn]
      Condition = local.whole ? null : { StringLike = { "s3:prefix" = [for p in var.prefixes : "${p}*"] } }
    },
    {
      enabled   = local.can_read
      Sid       = "ReadObjects"
      Effect    = "Allow"
      Action    = ["s3:GetObject", "s3:GetObjectVersion"]
      Resource  = local.object_arns
      Condition = null
    },
    {
      enabled   = local.can_write
      Sid       = "WriteObjects"
      Effect    = "Allow"
      Action    = ["s3:PutObject", "s3:AbortMultipartUpload"]
      Resource  = local.object_arns
      Condition = null
    },
    {
      enabled   = local.can_write && var.allow_delete
      Sid       = "DeleteObjects"
      Effect    = "Allow"
      Action    = ["s3:DeleteObject"]
      Resource  = local.object_arns
      Condition = null
    },
    {
      # Reading an object encrypted with a KMS key needs Decrypt on the key.
      enabled   = var.kms_key_arn != null && local.can_read
      Sid       = "DecryptWithBucketKey"
      Effect    = "Allow"
      Action    = ["kms:Decrypt"]
      Resource  = [var.kms_key_arn]
      Condition = null
    },
    {
      # Writing needs a data key. Multipart uploads also need Decrypt.
      enabled   = var.kms_key_arn != null && local.can_write
      Sid       = "EncryptWithBucketKey"
      Effect    = "Allow"
      Action    = ["kms:GenerateDataKey", "kms:Decrypt"]
      Resource  = [var.kms_key_arn]
      Condition = null
    },
  ]

  statements = [
    for s in local.candidates : { for k, v in s : k => v if k != "enabled" && v != null } if s.enabled
  ]

  policy_json = jsonencode({
    Version   = "2012-10-17"
    Statement = local.statements
  })
}

resource "aws_iam_policy" "this" {
  name        = var.policy_name
  description = "${var.access} access to the bucket ${var.bucket_name}${local.whole ? "" : " (prefixes: ${join(", ", var.prefixes)})"}"
  policy      = local.policy_json
  tags        = var.tags
}

resource "aws_iam_role_policy_attachment" "this" {
  for_each = toset(var.role_names)

  role       = each.value
  policy_arn = aws_iam_policy.this.arn
}

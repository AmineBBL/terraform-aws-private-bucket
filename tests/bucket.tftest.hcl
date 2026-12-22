# Tests for the bucket module.
#
# The AWS provider is mocked: no credentials, no account, no network call to AWS.
# Every run uses `command = plan`, so nothing is created, not even in the mock.

mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

variables {
  bucket_name = "unit-test-private-bucket"
}

run "defaults_block_all_public_access" {
  command = plan

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.this.block_public_acls,
      aws_s3_bucket_public_access_block.this.block_public_policy,
      aws_s3_bucket_public_access_block.this.ignore_public_acls,
      aws_s3_bucket_public_access_block.this.restrict_public_buckets,
    ])
    error_message = "All four public access block settings must be true."
  }

  assert {
    condition     = one(aws_s3_bucket_ownership_controls.this.rule).object_ownership == "BucketOwnerEnforced"
    error_message = "ACLs must be turned off with BucketOwnerEnforced."
  }

  assert {
    condition     = aws_s3_bucket.this.force_destroy == false
    error_message = "force_destroy must be off by default."
  }
}

run "defaults_encrypt_with_s3_managed_keys" {
  command = plan

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "Without a KMS key the bucket must use AES256."
  }

  assert {
    condition     = output.encryption == "AES256"
    error_message = "The encryption output must say AES256."
  }
}

run "kms_key_switches_to_sse_kms_with_a_bucket_key" {
  command = plan

  variables {
    kms_key_arn = "arn:aws:kms:eu-west-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab"
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "aws:kms"
    error_message = "With a KMS key the algorithm must be aws:kms."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).kms_master_key_id == var.kms_key_arn
    error_message = "The KMS key given as input must be the one used."
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.this.rule).bucket_key_enabled == true
    error_message = "The bucket key must be on with KMS."
  }
}

run "versioning_is_on_by_default_and_old_versions_expire" {
  command = plan

  assert {
    condition     = one(aws_s3_bucket_versioning.this.versioning_configuration).status == "Enabled"
    error_message = "Versioning must be enabled by default."
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.this.rule[0].noncurrent_version_expiration).noncurrent_days == 90
    error_message = "Old versions must expire after 90 days by default."
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.this.rule[0].abort_incomplete_multipart_upload).days_after_initiation == 7
    error_message = "Unfinished uploads must be removed after 7 days by default."
  }

  assert {
    condition     = length(aws_s3_bucket_lifecycle_configuration.this.rule[0].transition) == 0 && length(aws_s3_bucket_lifecycle_configuration.this.rule[0].expiration) == 0
    error_message = "By default current objects are neither moved nor deleted."
  }
}

run "versioning_off_suspends_and_drops_the_old_version_rule" {
  command = plan

  variables {
    versioning_enabled = false
  }

  assert {
    condition     = one(aws_s3_bucket_versioning.this.versioning_configuration).status == "Suspended"
    error_message = "versioning_enabled = false must suspend versioning."
  }

  assert {
    condition     = length(aws_s3_bucket_lifecycle_configuration.this.rule[0].noncurrent_version_expiration) == 0
    error_message = "There must be no rule on old versions when versioning is off."
  }
}

run "lifecycle_inputs_become_rules" {
  command = plan

  variables {
    transition_to_ia_days = 45
    expiration_days       = 400
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.this.rule[0].transition).days == 45 && one(aws_s3_bucket_lifecycle_configuration.this.rule[0].transition).storage_class == "STANDARD_IA"
    error_message = "transition_to_ia_days must create a transition to STANDARD_IA."
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.this.rule[0].expiration).days == 400
    error_message = "expiration_days must create an expiration."
  }
}

run "bucket_policy_denies_requests_without_tls" {
  command = plan

  assert {
    condition     = length(jsondecode(aws_s3_bucket_policy.this.policy).Statement) == 1
    error_message = "The bucket policy must hold exactly one statement."
  }

  assert {
    condition     = jsondecode(aws_s3_bucket_policy.this.policy).Statement[0].Effect == "Deny"
    error_message = "The bucket policy must only deny. It must not grant access."
  }

  assert {
    condition     = jsondecode(aws_s3_bucket_policy.this.policy).Statement[0].Condition.Bool["aws:SecureTransport"] == "false"
    error_message = "The deny must apply to requests without TLS."
  }

  assert {
    condition = jsondecode(aws_s3_bucket_policy.this.policy).Statement[0].Resource == [
      "arn:aws:s3:::unit-test-private-bucket",
      "arn:aws:s3:::unit-test-private-bucket/*",
    ]
    error_message = "The deny must cover the bucket and every object in it."
  }
}

run "rejects_a_bucket_name_with_capitals_or_underscores" {
  command = plan

  variables {
    bucket_name = "My_Bucket"
  }

  expect_failures = [var.bucket_name]
}

run "rejects_a_bucket_name_with_dots" {
  command = plan

  variables {
    bucket_name = "my.bucket.example"
  }

  expect_failures = [var.bucket_name]
}

run "rejects_a_kms_key_that_is_not_an_arn" {
  command = plan

  variables {
    kms_key_arn = "alias/my-key"
  }

  expect_failures = [var.kms_key_arn]
}

run "rejects_a_transition_before_30_days" {
  command = plan

  variables {
    transition_to_ia_days = 7
  }

  expect_failures = [var.transition_to_ia_days]
}

run "rejects_an_expiration_before_the_transition" {
  command = plan

  variables {
    transition_to_ia_days = 60
    expiration_days       = 45
  }

  expect_failures = [aws_s3_bucket_lifecycle_configuration.this]
}

run "arns_follow_the_partition" {
  command = plan

  # China and GovCloud use other partitions. The ARNs must not be fixed to "aws".
  override_data {
    target = data.aws_partition.current
    values = {
      partition = "aws-cn"
    }
  }

  variables {
    kms_key_arn = "arn:aws-cn:kms:cn-north-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab"
  }

  assert {
    condition = jsondecode(aws_s3_bucket_policy.this.policy).Statement[0].Resource == [
      "arn:aws-cn:s3:::unit-test-private-bucket",
      "arn:aws-cn:s3:::unit-test-private-bucket/*",
    ]
    error_message = "The bucket policy must use the partition of the provider."
  }

  assert {
    condition     = output.encryption == "aws:kms"
    error_message = "A KMS key ARN of another partition must be accepted."
  }
}

# Tests for modules/access.
#
# The AWS provider is mocked: no credentials, no account, no network call to AWS.
# Every run uses `command = plan`.

mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }
}

variables {
  policy_name = "unit-test-policy"
  bucket_name = "unit-test-private-bucket"
  access      = "read"
}

run "read_allows_list_and_get_only" {
  command = plan

  module {
    source = "./modules/access"
  }

  assert {
    condition     = output.statement_ids == ["ListBucket", "ReadObjects"]
    error_message = "read must hold ListBucket and ReadObjects, nothing else."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[1].Action == ["s3:GetObject", "s3:GetObjectVersion"]
    error_message = "ReadObjects must allow GetObject and GetObjectVersion only."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[0].Resource == ["arn:aws:s3:::unit-test-private-bucket"]
    error_message = "ListBucket must be on the bucket ARN."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[1].Resource == ["arn:aws:s3:::unit-test-private-bucket/*"]
    error_message = "ReadObjects must be on the object ARNs."
  }

  assert {
    condition     = !strcontains(output.policy_json, "s3:*") && !strcontains(output.policy_json, "Put") && !strcontains(output.policy_json, "Delete")
    error_message = "read must not hold a wildcard action, a Put or a Delete."
  }
}

run "write_cannot_read_list_or_delete" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access = "write"
  }

  assert {
    condition     = output.statement_ids == ["WriteObjects"]
    error_message = "write must hold WriteObjects only."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[0].Action == ["s3:PutObject", "s3:AbortMultipartUpload"]
    error_message = "WriteObjects must allow PutObject and AbortMultipartUpload only."
  }

  assert {
    condition     = !strcontains(output.policy_json, "GetObject") && !strcontains(output.policy_json, "ListBucket") && !strcontains(output.policy_json, "DeleteObject")
    error_message = "write must not allow reading, listing or deleting."
  }
}

run "the_widest_policy_has_no_wildcard_action" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access       = "read_write"
    allow_delete = true
    kms_key_arn  = "arn:aws:kms:eu-west-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab"
  }

  assert {
    condition = alltrue([
      for action in flatten([for s in jsondecode(output.policy_json).Statement : s.Action]) : !strcontains(action, "*")
    ])
    error_message = "No action in the policy may hold a wildcard."
  }

  assert {
    condition     = alltrue([for s in jsondecode(output.policy_json).Statement : s.Effect == "Allow" && !can(s.Principal)])
    error_message = "Every statement is an Allow with no Principal: this is an identity policy."
  }
}

run "delete_is_a_separate_choice" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access       = "read_write"
    allow_delete = true
  }

  assert {
    condition     = output.statement_ids == ["ListBucket", "ReadObjects", "WriteObjects", "DeleteObjects"]
    error_message = "read_write with allow_delete must hold the four S3 statements."
  }
}

run "allow_delete_does_nothing_for_read" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access       = "read"
    allow_delete = true
  }

  assert {
    condition     = !contains(output.statement_ids, "DeleteObjects")
    error_message = "A read policy must never allow deleting."
  }
}

run "prefixes_limit_objects_and_listing" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access   = "read_write"
    prefixes = ["reports/", "exports/2026/"]
  }

  assert {
    condition = jsondecode(output.policy_json).Statement[1].Resource == [
      "arn:aws:s3:::unit-test-private-bucket/reports/*",
      "arn:aws:s3:::unit-test-private-bucket/exports/2026/*",
    ]
    error_message = "Object statements must be limited to the prefixes."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[0].Condition.StringLike["s3:prefix"] == ["reports/*", "exports/2026/*"]
    error_message = "ListBucket must be limited to the prefixes with a condition."
  }

  assert {
    condition     = !strcontains(output.policy_json, "unit-test-private-bucket/*")
    error_message = "With prefixes, no statement may cover the whole bucket."
  }
}

run "kms_actions_follow_the_access" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access      = "read"
    kms_key_arn = "arn:aws:kms:eu-west-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab"
  }

  assert {
    condition     = output.statement_ids == ["ListBucket", "ReadObjects", "DecryptWithBucketKey"]
    error_message = "A reader of a KMS bucket needs Decrypt and nothing more."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[2].Resource == [var.kms_key_arn]
    error_message = "The KMS statement must name the key, not a wildcard."
  }

  assert {
    condition     = !strcontains(output.policy_json, "GenerateDataKey")
    error_message = "A reader must not be able to create data keys."
  }
}

run "no_kms_statement_without_a_key" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access = "read_write"
  }

  assert {
    condition     = !strcontains(output.policy_json, "kms:")
    error_message = "Without a KMS key the policy must hold no KMS action."
  }
}

run "policy_is_attached_to_each_role" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    role_names = ["report-job", "dashboard"]
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.this) == 2
    error_message = "There must be one attachment per role."
  }

  assert {
    condition     = aws_iam_role_policy_attachment.this["report-job"].role == "report-job"
    error_message = "The attachment must target the role given as input."
  }
}

run "rejects_an_unknown_access" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    access = "admin"
  }

  expect_failures = [var.access]
}

run "rejects_a_prefix_without_a_final_slash" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    prefixes = ["reports"]
  }

  expect_failures = [var.prefixes]
}

run "rejects_a_prefix_with_a_wildcard" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    prefixes = ["reports/*/"]
  }

  expect_failures = [var.prefixes]
}

run "rejects_a_bucket_name_with_a_wildcard" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    bucket_name = "unit-test-*"
  }

  expect_failures = [var.bucket_name]
}

run "rejects_a_kms_key_that_is_a_wildcard_or_an_alias" {
  command = plan

  module {
    source = "./modules/access"
  }

  variables {
    kms_key_arn = "arn:aws:kms:eu-west-1:111111111111:key/*"
  }

  expect_failures = [var.kms_key_arn]
}

run "arns_follow_the_partition" {
  command = plan

  module {
    source = "./modules/access"
  }

  # China and GovCloud use other partitions. The ARNs must not be fixed to "aws".
  override_data {
    target = data.aws_partition.current
    values = {
      partition = "aws-us-gov"
    }
  }

  variables {
    access      = "read_write"
    prefixes    = ["reports/"]
    kms_key_arn = "arn:aws-us-gov:kms:us-gov-west-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab"
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[0].Resource == ["arn:aws-us-gov:s3:::unit-test-private-bucket"]
    error_message = "ListBucket must use the partition of the provider."
  }

  assert {
    condition     = jsondecode(output.policy_json).Statement[1].Resource == ["arn:aws-us-gov:s3:::unit-test-private-bucket/reports/*"]
    error_message = "The object ARNs must use the partition of the provider."
  }

  assert {
    condition     = !strcontains(output.policy_json, "arn:aws:")
    error_message = "No ARN of the policy may be in the default partition."
  }
}

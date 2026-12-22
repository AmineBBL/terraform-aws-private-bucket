# terraform-aws-private-bucket

Two small Terraform modules for AWS.
The root module creates a private S3 bucket with safe settings.
The `modules/access` module creates an IAM policy that gives read or write access to that bucket, and nothing more.

## Why

A bucket needs six or seven resources before it is safe, and it is easy to forget one.
The access policy is then often written with `s3:*` because it is faster.
These two modules put both in one place, with inputs that are checked before anything is created.

## Status

This is a small example module.
It was never applied to an AWS account, and no plan was run against a real account.
It was checked with `terraform fmt`, `terraform validate` and `terraform test` with a mocked provider. See "Limits" below.

## What the bucket module creates

- The bucket.
- A public access block with the four settings on.
- Object ownership set to `BucketOwnerEnforced`, so ACLs are off.
- Encryption at rest. SSE-S3 by default, SSE-KMS with a bucket key when you pass `kms_key_arn`.
- Versioning, on by default.
- Lifecycle rules: remove unfinished multipart uploads, expire old versions, and as options move objects to STANDARD_IA and expire them.
- A bucket policy that denies every request that does not use TLS.

## Use

```hcl
module "bucket" {
  source = "github.com/AmineBBL/terraform-aws-private-bucket"

  bucket_name           = "my-app-reports"
  transition_to_ia_days = 30
  expiration_days       = 730
}

module "writer" {
  source = "github.com/AmineBBL/terraform-aws-private-bucket//modules/access"

  policy_name = "my-app-reports-write"
  bucket_name = module.bucket.bucket_name
  access      = "write"
  prefixes    = ["reports/"]
  kms_key_arn = module.bucket.kms_key_arn
  role_names  = ["my-report-job"]
}
```

A full example with a writer and a reader is in `examples/complete`.

## Inputs of the bucket module

| Name | Default | Meaning |
| --- | --- | --- |
| `bucket_name` | required | Lower case letters, digits and hyphens, 3 to 63 characters. Dots are refused. |
| `kms_key_arn` | `null` | Full ARN of a KMS key. Null means SSE-S3. |
| `versioning_enabled` | `true` | Keep old versions of objects. |
| `noncurrent_version_expiration_days` | `90` | Delete old versions after this many days. Null keeps them. |
| `transition_to_ia_days` | `null` | Move objects to STANDARD_IA after this many days. 30 or more. |
| `expiration_days` | `null` | Delete current objects after this many days. Must be later than the transition. |
| `abort_incomplete_multipart_days` | `7` | Remove the parts of unfinished uploads. |
| `force_destroy` | `false` | Let Terraform delete a bucket that still holds objects. |
| `tags` | `{}` | Tags on the bucket. |

Outputs: `bucket_name`, `bucket_arn`, `bucket_regional_domain_name`, `encryption`, `kms_key_arn`.

## Inputs of the access module

| Name | Default | Meaning |
| --- | --- | --- |
| `policy_name` | required | Name of the IAM policy. |
| `bucket_name` | required | Bucket the policy gives access to. |
| `access` | required | `read`, `write` or `read_write`. |
| `prefixes` | `[]` | Key prefixes the policy is limited to, like `reports/`. Empty means the whole bucket. |
| `allow_delete` | `false` | Also allow deleting objects. Used only with `write` or `read_write`. |
| `kms_key_arn` | `null` | KMS key of the bucket. Adds the KMS actions that the access needs. |
| `role_names` | `[]` | IAM roles to attach the policy to. |
| `tags` | `{}` | Tags on the policy. |

Outputs: `policy_arn`, `policy_json`, `statement_ids`.

What each access gives:

| Access | S3 actions | KMS actions, when a key is set |
| --- | --- | --- |
| `read` | `ListBucket`, `GetObject` | `Decrypt` |
| `write` | `PutObject`, `AbortMultipartUpload` | `GenerateDataKey`, `Decrypt` (multipart uploads need it) |
| `read_write` | both lines above | both |
| `allow_delete` | adds `DeleteObject` | |

## Check it in one minute

You need Terraform 1.7 or later for the tests, because they use `mock_provider`.
The modules themselves ask for Terraform 1.5 or later and the AWS provider 5.0 or later.
No AWS account and no credentials are needed.

```sh
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
terraform test
```

`terraform init` downloads the AWS provider from the public registry. Nothing else uses the network.

Real output of `terraform validate` and `terraform test`, with Terraform 1.8.0 and the AWS provider 6.75.0:

```text
Success! The configuration is valid.

tests/access.tftest.hcl... in progress
  run "read_allows_list_and_get_only"... pass
  run "write_cannot_read_list_or_delete"... pass
  run "the_widest_policy_has_no_wildcard_action"... pass
  run "delete_is_a_separate_choice"... pass
  run "allow_delete_does_nothing_for_read"... pass
  run "prefixes_limit_objects_and_listing"... pass
  run "kms_actions_follow_the_access"... pass
  run "no_kms_statement_without_a_key"... pass
  run "policy_is_attached_to_each_role"... pass
  run "rejects_an_unknown_access"... pass
  run "rejects_a_prefix_without_a_final_slash"... pass
  run "rejects_a_prefix_with_a_wildcard"... pass
tests/access.tftest.hcl... tearing down
tests/access.tftest.hcl... pass
tests/bucket.tftest.hcl... in progress
  run "defaults_block_all_public_access"... pass
  run "defaults_encrypt_with_s3_managed_keys"... pass
  run "kms_key_switches_to_sse_kms_with_a_bucket_key"... pass
  run "versioning_is_on_by_default_and_old_versions_expire"... pass
  run "versioning_off_suspends_and_drops_the_old_version_rule"... pass
  run "lifecycle_inputs_become_rules"... pass
  run "bucket_policy_denies_requests_without_tls"... pass
  run "rejects_a_bucket_name_with_capitals_or_underscores"... pass
  run "rejects_a_bucket_name_with_dots"... pass
  run "rejects_a_kms_key_that_is_not_an_arn"... pass
  run "rejects_a_transition_before_30_days"... pass
  run "rejects_an_expiration_before_the_transition"... pass
tests/bucket.tftest.hcl... tearing down
tests/bucket.tftest.hcl... pass

Success! 24 passed, 0 failed.
```

`terraform fmt -check -recursive` prints nothing and exits with 0.

The example is checked the same way:

```sh
cd examples/complete
terraform init -backend=false
terraform validate
```

```text
Success! The configuration is valid.
```

## How the tests work

Every run uses `command = plan` with `mock_provider "aws"`.
The mock provider answers in place of AWS, so no request leaves the machine and no credentials are read.
The tests check the planned values: the four public access settings, the encryption algorithm, the lifecycle rules, and the JSON of the policies.
Other runs pass a wrong input and expect the validation to refuse it.

## Design choices

- Safe settings are not inputs. There is no variable to turn off the public access block, the encryption or the TLS rule. A caller who needs a public bucket should use another module.
- Policies are built with `jsonencode` and not with the `aws_iam_policy_document` data source. The JSON is then known at plan time, so the tests can read it without AWS.
- The access policy is a list of candidate statements, each with an `enabled` flag. It is easy to read which input turns on which statement.
- Delete is a separate choice. `write` alone can not remove or read objects.
- With prefixes, `ListBucket` is limited with an `s3:prefix` condition, so a role can not list keys outside its prefixes.
- Dots are refused in bucket names. They are legal in S3 but they break TLS on virtual-hosted URLs.
- The rule "expiration must be later than the transition" needs two variables. Terraform 1.5 to 1.8 can not check that in a variable validation, so it is a `precondition` on the lifecycle resource.
- The access module is separate from the bucket module. One bucket often has several readers and writers, and access can be added later without touching the bucket.

## Limits

- Never applied. A plan with a mocked provider checks the configuration and the values the module sends. It does not prove that the AWS API accepts every combination.
- The AWS provider 6.x also accepts this configuration at validate time. Versions 5.x are allowed by the constraint but were not tested.
- Only tested with Terraform 1.8.0.
- The access module gives the policy to IAM roles only. Users and groups are not handled.
- With `kms_key_arn`, the key policy must also let the role use the key. This module does not manage the key.
- `prefixes` are checked for shape only. The module does not know if objects exist under them.

## Not done

- Replication to another region.
- Access logging and event notifications.
- Object Lock.
- CORS and static website hosting.
- Creating the KMS key.
- Cross-account access.

## License

MIT. See `LICENSE`.

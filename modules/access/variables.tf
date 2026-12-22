variable "policy_name" {
  description = "Name of the IAM policy to create."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,128}$", var.policy_name))
    error_message = "policy_name must be 1 to 128 characters: letters, digits and + = , . @ _ -"
  }
}

variable "bucket_name" {
  description = "Name of the bucket the policy gives access to."
  type        = string

  validation {
    # The name goes into the resource ARNs. A * or a ? there would match other buckets.
    # Dots are accepted here: the bucket may be an older one, not made by the root module.
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be the name of one bucket: 3 to 63 lower case letters, digits, hyphens and dots. Wildcards are refused."
  }
}

variable "access" {
  description = "What the policy allows: read, write or read_write."
  type        = string

  validation {
    condition     = contains(["read", "write", "read_write"], var.access)
    error_message = "access must be read, write or read_write."
  }
}

variable "prefixes" {
  description = "Key prefixes the policy is limited to, for example [\"reports/\"]. An empty list means the whole bucket."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for p in var.prefixes : can(regex("^[^/*?][^*?]*/$", p))])
    error_message = "Each prefix must end with a slash, must not start with a slash, and must not hold * or ?. Example: reports/2026/"
  }
}

variable "allow_delete" {
  description = "Also allow deleting objects. Only used when access is write or read_write."
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "KMS key of the bucket, when it uses one. The policy then allows the KMS actions that the access needs."
  type        = string
  default     = null

  validation {
    # Same rule as the bucket module. An alias or a * would not name one key.
    condition     = var.kms_key_arn == null ? true : can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/[^*?]+$", var.kms_key_arn))
    error_message = "kms_key_arn must be the full ARN of one KMS key, for example arn:aws:kms:eu-west-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab."
  }
}

variable "role_names" {
  description = "Names of IAM roles to attach the policy to."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags to put on the policy."
  type        = map(string)
  default     = {}
}

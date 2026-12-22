variable "bucket_name" {
  description = "Name of the bucket. Lower case letters, digits and hyphens, 3 to 63 characters."
  type        = string

  validation {
    # Dots are legal in S3 names but they break TLS on virtual-hosted URLs, so they are refused here.
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be 3 to 63 characters: lower case letters, digits and hyphens, and must start and end with a letter or a digit."
  }
}

variable "kms_key_arn" {
  description = "ARN of a KMS key for encryption at rest. Leave null to use keys managed by S3 (SSE-S3)."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null ? true : can(regex("^arn:aws[a-z-]*:kms:[a-z0-9-]+:[0-9]{12}:key/.+$", var.kms_key_arn))
    error_message = "kms_key_arn must be the full ARN of a KMS key, for example arn:aws:kms:eu-west-1:111111111111:key/1234abcd-12ab-34cd-56ef-1234567890ab."
  }
}

variable "versioning_enabled" {
  description = "Keep old versions of objects. Set to false only for data that can be rebuilt."
  type        = bool
  default     = true
}

variable "noncurrent_version_expiration_days" {
  description = "Delete old versions of an object this many days after they stop being the current one. Null keeps them for ever. Ignored when versioning is off."
  type        = number
  default     = 90

  validation {
    condition     = var.noncurrent_version_expiration_days == null ? true : var.noncurrent_version_expiration_days >= 1
    error_message = "noncurrent_version_expiration_days must be 1 or more, or null."
  }
}

variable "transition_to_ia_days" {
  description = "Move objects to the STANDARD_IA storage class after this many days. Null keeps them in STANDARD."
  type        = number
  default     = null

  validation {
    # S3 refuses a transition to STANDARD_IA before 30 days.
    condition     = var.transition_to_ia_days == null ? true : var.transition_to_ia_days >= 30
    error_message = "transition_to_ia_days must be 30 or more, or null. S3 does not move objects to STANDARD_IA earlier."
  }
}

variable "expiration_days" {
  description = "Delete current objects after this many days. Null never deletes them. Must be later than transition_to_ia_days."
  type        = number
  default     = null

  validation {
    condition     = var.expiration_days == null ? true : var.expiration_days >= 1
    error_message = "expiration_days must be 1 or more, or null."
  }
}

variable "abort_incomplete_multipart_days" {
  description = "Remove the parts of uploads that were started and never finished, after this many days."
  type        = number
  default     = 7

  validation {
    condition     = var.abort_incomplete_multipart_days >= 1
    error_message = "abort_incomplete_multipart_days must be 1 or more."
  }
}

variable "force_destroy" {
  description = "Let Terraform delete the bucket even when it still holds objects. Keep false for data you care about."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags to put on the bucket."
  type        = map(string)
  default     = {}
}

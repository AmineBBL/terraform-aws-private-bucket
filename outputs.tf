output "bucket_name" {
  description = "Name of the bucket."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "ARN of the bucket."
  value       = aws_s3_bucket.this.arn
}

output "bucket_regional_domain_name" {
  description = "Regional domain name of the bucket, for clients that need the endpoint."
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}

output "encryption" {
  description = "Encryption at rest in use: AES256 (keys managed by S3) or aws:kms."
  value       = local.use_kms ? "aws:kms" : "AES256"
}

output "kms_key_arn" {
  description = "The KMS key given as input, or null. Pass it to modules/access so readers and writers can use the key."
  value       = var.kms_key_arn
}

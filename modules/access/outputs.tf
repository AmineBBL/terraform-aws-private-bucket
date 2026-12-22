output "policy_arn" {
  description = "ARN of the IAM policy."
  value       = aws_iam_policy.this.arn
}

output "policy_json" {
  description = "The policy document, as JSON. Useful to review what is allowed."
  value       = local.policy_json
}

output "statement_ids" {
  description = "The Sid of every statement in the policy."
  value       = [for s in local.statements : s.Sid]
}

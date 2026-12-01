output "plan_role_arn" {
  description = "Role used by pull request jobs (read only)"
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role used by deploy jobs in the dev and prod environments"
  value       = aws_iam_role.apply.arn
}
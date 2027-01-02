output "plan_role_arn" {
  description = "Role used by pull request jobs (read only)"
  value       = aws_iam_role.plan.arn
}

output "apply_role_arn" {
  description = "Role used by deploy jobs in the dev and prod environments"
  value       = aws_iam_role.apply.arn
}

output "workload_boundary_arn" {
  description = "Permissions boundary every pipeline-created role must carry"
  value       = aws_iam_policy.workload_boundary.arn
}

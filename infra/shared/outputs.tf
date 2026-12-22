output "repository_urls" {
  description = "Map of service name to ECR repository URL"
  value       = { for name, repo in aws_ecr_repository.this : name => repo.repository_url }
}

output "zone_name_servers" {
  description = "Add these as an NS record in the parent zone (real account)"
  value       = aws_route53_zone.invoiceflow.name_servers
}

output "zone_id" {
  value = aws_route53_zone.invoiceflow.zone_id
}

output "alerts_topic_arn" {
  value = aws_sns_topic.alerts.arn
}
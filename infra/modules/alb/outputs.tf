output "target_group_arns" {
  value = { for name, tg in aws_lb_target_group.service : name => tg.arn }
}

output "alb_security_group_id" {
  value = aws_security_group.alb.id
}

output "url" {
  value = "https://${var.domain_name}"
}

output "alb_arn_suffix" {
  value = aws_lb.this.arn_suffix
}

output "target_group_arn_suffixes" {
  value = { for name, tg in aws_lb_target_group.service : name => tg.arn_suffix }
}
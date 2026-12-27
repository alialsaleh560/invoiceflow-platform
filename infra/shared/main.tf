locals {
  # One image repository per service. New services start in dev, so dev's
  # services.yaml is the full list.
  repositories = toset(keys(yamldecode(file("${path.module}/../envs/dev/services.yaml"))))
}

resource "aws_ecr_repository" "this" {
  for_each = local.repositories

  name                 = "invoiceflow-${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_route53_zone" "invoiceflow" {
  name = "invoiceflow.alialsaleh-cloud.com"
}

# Delete untagged images after 7 days, and keep at most 20 tagged images
resource "aws_ecr_lifecycle_policy" "this" {
  for_each   = aws_ecr_repository.this
  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Remove untagged images after 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep the last 20 images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 20
        }
        action = { type = "expire" }
      }
    ]
  })
}

resource "aws_sns_topic" "alerts" {
  name = "invoiceflow-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == null ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
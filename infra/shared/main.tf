locals {
  # One image repository per service that runs in dev or prod. Reading both
  # files means removing a service from dev can't delete images prod still runs.
  dev_services  = keys(yamldecode(file("${path.module}/../envs/dev/services.yaml")))
  prod_services = keys(yamldecode(file("${path.module}/../envs/prod/services.yaml")))
  repositories  = toset(concat(local.dev_services, local.prod_services))
}

resource "aws_ecr_repository" "this" {
  for_each = local.repositories

  name                 = "invoiceflow-${each.key}"
  image_tag_mutability = "IMMUTABLE"

  # A retired service keeps its repository and images (its rollback history).
  # When a name disappears from both services.yaml files, OpenTofu forgets the
  # repository instead of deleting it. Bringing the service back needs an
  # import block. No force_delete, so even a manual delete stops if images exist.
  lifecycle {
    destroy = false
  }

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

  # Kept with the repository, so a retired service's old images still expire.
  lifecycle {
    destroy = false
  }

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
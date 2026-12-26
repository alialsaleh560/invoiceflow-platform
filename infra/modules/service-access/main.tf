# The permission menu. Teams switch items on in services.yaml.
# Each item maps to one least-privilege statement written here, by the platform.
# Teams never write IAM themselves.

locals {
  a = var.access

  statements = concat(
    try(local.a.s3_sign_uploads, false) ? [{
      sid       = "SignUploadUrls"
      actions   = ["s3:PutObject"]
      resources = ["${var.bucket_arn}/uploads/*"]
    }] : [],
    try(local.a.s3_sign_reports, false) ? [{
      sid       = "SignReportUrls"
      actions   = ["s3:GetObject"]
      resources = ["${var.bucket_arn}/reports/*"]
    }] : [],
    try(local.a.consume_jobs, false) ? [{
      sid       = "ConsumeJobs"
      actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
      resources = [var.queue_arn]
    }] : [],
    try(local.a.s3_read_uploads, false) ? [{
      sid       = "ReadUploads"
      actions   = ["s3:GetObject"]
      resources = ["${var.bucket_arn}/uploads/*"]
    }] : [],
    try(local.a.s3_write_reports, false) ? [{
      sid       = "WriteReports"
      actions   = ["s3:PutObject"]
      resources = ["${var.bucket_arn}/reports/*"]
    }] : [],
    try(local.a.database, false) ? [{
      sid       = "ReadDbSecret"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = [var.db_secret_arn]
    }] : [],
  )
}

data "aws_iam_policy_document" "this" {
  count = length(local.statements) > 0 ? 1 : 0

  dynamic "statement" {
    for_each = local.statements
    content {
      sid       = statement.value.sid
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}

resource "aws_iam_role_policy" "this" {
  count  = length(local.statements) > 0 ? 1 : 0
  name   = "app-access"
  role   = var.role_name
  policy = data.aws_iam_policy_document.this[0].json
}

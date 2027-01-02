terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

provider "aws" {
  region = "eu-central-1"

  # every resource gets these tags automatically
  default_tags {
    tags = {
      Project     = "invoiceflow"
      Environment = "shared"
      ManagedBy   = "opentofu"
      Owner       = "ali"
      CostCenter  = "platform"
    }
  }
}

# The OIDC provider already exists . Read itdon't create it.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = "eu-central-1"
  gh_repo    = "repo:alialsaleh560@211395474/invoiceflow-platform@1479745825"
}

# ---------- Plan role: used on every pull request, read only ----------
resource "aws_iam_role" "plan" {
  name = "invoiceflow-github-plan"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = data.aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        StringLike   = { "token.actions.githubusercontent.com:sub" = "${local.gh_repo}:*" }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# Only the lock files for this project's state
resource "aws_iam_role_policy" "plan_state_lock" {
  name = "state-lock"
  role = aws_iam_role.plan.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:PutObject", "s3:DeleteObject"]
      Resource = "arn:aws:s3:::tfstate-${local.account_id}-euc1/invoiceflow/*"
    }]
  })
}

# -Apply role: only from the dev and prod environments ----------
resource "aws_iam_role" "apply" {
  name = "invoiceflow-github-apply"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = data.aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = [
            "${local.gh_repo}:environment:dev",
            "${local.gh_repo}:environment:prod",
            "${local.gh_repo}:environment:shared",
          ]
        }
      }
    }]
  })
}

# Everything except IAM
resource "aws_iam_role_policy_attachment" "apply_poweruser" {
  role       = aws_iam_role.apply.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

# IAM, but only for roles whose names start with "invoiceflow-"
resource "aws_iam_role_policy" "apply_iam" {
  name = "manage-invoiceflow-roles"
  role = aws_iam_role.apply.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:UpdateRole",
          "iam:TagRole", "iam:UntagRole", "iam:UpdateAssumeRolePolicy",
          "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
          "iam:AttachRolePolicy", "iam:DetachRolePolicy",
          "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
          "iam:ListInstanceProfilesForRole", "iam:PassRole",
          "iam:PutRolePermissionsBoundary"
        ]
        Resource = [
          "arn:aws:iam::${local.account_id}:role/invoiceflow-dev-*",
          "arn:aws:iam::${local.account_id}:role/invoiceflow-prod-*",
        ]
      },
      {
        Effect   = "Allow"
        Action   = "iam:CreateServiceLinkedRole"
        Resource = "*"
      },
      {
        Effect   = "Deny"
        Action   = "iam:*"
        Resource = "arn:aws:iam::${local.account_id}:role/invoiceflow-github-*"
      }
    ]
  })
}

# ---------- The ceiling for every role the pipeline creates ----------
# A permissions boundary is the most a role can ever do, whatever policies are
# attached to it. What a role can really do is what its policies allow AND what
# this boundary allows. Only the overlap counts.
#
# It lives here, in the bootstrap, so the pipeline can't raise its own ceiling.
# A new AWS service for the apps (for example Textract) means a change here first,
# applied by hand.
resource "aws_iam_policy" "workload_boundary" {
  name        = "invoiceflow-workload-boundary"
  description = "The most any invoiceflow app role can do, whatever is attached to it"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*" # this action has no resource to scope to
      },
      {
        Sid    = "PullProjectImages"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
        ]
        Resource = "arn:aws:ecr:${local.region}:${local.account_id}:repository/invoiceflow-*"
      },
      {
        Sid      = "WriteProjectLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${local.region}:${local.account_id}:log-group:/ecs/invoiceflow-*:*"
      },
      {
        Sid      = "ProjectFiles"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "arn:aws:s3:::invoiceflow-*-files-${local.account_id}/*"
      },
      {
        Sid      = "ProjectQueues"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
        Resource = "arn:aws:sqs:${local.region}:${local.account_id}:invoiceflow-*"
      },
      {
        Sid      = "DatabasePassword"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:rds!*"
      },
      {
        Sid      = "DecryptThroughSecretsManager"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = "arn:aws:kms:${local.region}:${local.account_id}:key/*"
        Condition = {
          StringEquals = { "kms:ViaService" = "secretsmanager.${local.region}.amazonaws.com" }
        }
      },
    ]
  })
}

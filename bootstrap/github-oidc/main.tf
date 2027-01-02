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

# Only the AWS services this project uses. This replaced PowerUserAccess, which
# allowed every service except IAM, including launching servers and Lambda functions.
# A new service (for example Textract) fails with AccessDenied until it is added here.
resource "aws_iam_role_policy" "apply_services" {
  # The deploy role has to create and delete the project's resources, so it needs
  # broad write access to these services. Skipped here only, not in .checkov.yaml,
  # so the same checks still run on every app role's policy.
  #checkov:skip=CKV_AWS_287:Deploy role, limited to the project's services
  #checkov:skip=CKV_AWS_288:Deploy role, limited to the project's services
  #checkov:skip=CKV_AWS_289:Deploy role, limited to the project's services; IAM is in apply_iam with a boundary
  #checkov:skip=CKV_AWS_290:Deploy role, limited to the project's services
  #checkov:skip=CKV_AWS_355:Deploy role, limited to the project's services
  name = "project-services"
  role = aws_iam_role.apply.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ProjectServices"
        Effect = "Allow"
        Action = [
          "ec2:*", # VPC, subnets, security groups, NAT. Launching servers is denied below.
          "elasticloadbalancing:*",
          "ecs:*",
          "ecr:*",
          "rds:*",
          "s3:*",
          "sqs:*",
          "sns:*",
          "cloudwatch:*",
          "logs:*",
          "route53:*",
          "acm:*",
          "application-autoscaling:*",
          "secretsmanager:*", # RDS creates the database password secret as the caller
        ]
        Resource = "*"
      },
      {
        Sid      = "KeysForRdsAndSecrets"
        Effect   = "Allow"
        Action   = ["kms:DescribeKey", "kms:CreateGrant", "kms:Decrypt", "kms:GenerateDataKey*"]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = [
              "rds.${local.region}.amazonaws.com",
              "secretsmanager.${local.region}.amazonaws.com",
            ]
          }
        }
      },
      {
        Sid    = "NoServers"
        Effect = "Deny"
        Action = [
          "ec2:RunInstances",
          "ec2:StartInstances",
          "ec2:RequestSpotInstances",
          "ec2:RequestSpotFleet",
          "ec2:CreateFleet",
          "ec2:RunScheduledInstances",
          "ec2:CreateLaunchTemplate",
          "ec2:CreateLaunchTemplateVersion",
          "ec2:AssociateIamInstanceProfile",
          "ec2:ReplaceIamInstanceProfileAssociation",
        ]
        Resource = "*"
      },
    ]
  })
}

# IAM, only for invoiceflow-dev-* and invoiceflow-prod-* roles, and only with the boundary
locals {
  app_roles = [
    "arn:aws:iam::${local.account_id}:role/invoiceflow-dev-*",
    "arn:aws:iam::${local.account_id}:role/invoiceflow-prod-*",
  ]
}

resource "aws_iam_role_policy" "apply_iam" {
  name = "manage-invoiceflow-roles"
  role = aws_iam_role.apply.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Reading, tagging and deleting roles can't give anyone more power
        Sid    = "ReadAndDeleteAppRoles"
        Effect = "Allow"
        Action = [
          "iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies",
          "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
          "iam:TagRole", "iam:UntagRole", "iam:UpdateRole",
          "iam:UpdateAssumeRolePolicy", "iam:DeleteRole",
        ]
        Resource = local.app_roles
      },
      {
        # Creating a role or changing its permissions only works if the role
        # carries the boundary. Attaching AdministratorAccess to such a role
        # still can't go past the boundary.
        Sid    = "ChangeAppRolesOnlyWithBoundary"
        Effect = "Allow"
        Action = [
          "iam:CreateRole", "iam:PutRolePermissionsBoundary",
          "iam:PutRolePolicy", "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy", "iam:DetachRolePolicy",
        ]
        Resource = local.app_roles
        Condition = {
          StringEquals = { "iam:PermissionsBoundary" = aws_iam_policy.workload_boundary.arn }
        }
      },
      {
        # App roles can only be handed to ECS tasks, not to Lambda or servers
        Sid       = "PassAppRolesToEcsOnly"
        Effect    = "Allow"
        Action    = "iam:PassRole"
        Resource  = local.app_roles
        Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } }
      },
      {
        # AWS creates these the first time a service is used in the account
        Sid      = "ServiceLinkedRoles"
        Effect   = "Allow"
        Action   = "iam:CreateServiceLinkedRole"
        Resource = "arn:aws:iam::${local.account_id}:role/aws-service-role/*"
        Condition = {
          StringEquals = {
            "iam:AWSServiceName" = [
              "ecs.amazonaws.com",
              "ecs.application-autoscaling.amazonaws.com",
              "elasticloadbalancing.amazonaws.com",
              "rds.amazonaws.com",
            ]
          }
        }
      },
      {
        Sid      = "NeverRemoveTheBoundary"
        Effect   = "Deny"
        Action   = "iam:DeleteRolePermissionsBoundary"
        Resource = "*"
      },
      {
        Sid    = "NeverChangeTheBoundaryItself"
        Effect = "Deny"
        Action = [
          "iam:CreatePolicyVersion", "iam:DeletePolicy", "iam:DeletePolicyVersion",
          "iam:SetDefaultPolicyVersion",
        ]
        Resource = aws_iam_policy.workload_boundary.arn
      },
      {
        Sid      = "NeverTouchTheGithubRoles"
        Effect   = "Deny"
        Action   = "iam:*"
        Resource = "arn:aws:iam::${local.account_id}:role/invoiceflow-github-*"
      },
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

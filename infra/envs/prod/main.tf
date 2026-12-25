module "network" {
  source             = "../../modules/network"
  name               = "invoiceflow-prod"
  cidr               = "10.40.0.0/16"
  az_count           = 2
  single_nat_gateway = false
}

data "aws_route53_zone" "this" {
  name = "invoiceflow.alialsaleh-cloud.com"
}

module "alb" {
  source            = "../../modules/alb"
  name              = "invoiceflow-prod"
  vpc_id            = module.network.vpc_id
  vpc_cidr          = module.network.vpc_cidr
  public_subnet_ids = module.network.public_subnet_ids
  domain_name       = "prod.invoiceflow.alialsaleh-cloud.com"
  zone_id           = data.aws_route53_zone.this.zone_id
}

resource "aws_ecs_cluster" "this" {
  name = "invoiceflow-prod"
}

data "aws_ecr_repository" "api" {
  name = "invoiceflow-api"
}

module "api" {
  source        = "../../modules/ecs-service"
  name          = "invoiceflow-prod-api"
  cluster_arn   = aws_ecs_cluster.this.arn
  image         = "${data.aws_ecr_repository.api.repository_url}:${var.image_tag}"
  desired_count = 2

  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  environment = {
    AWS_REGION    = "eu-central-1"
    BUCKET_NAME   = module.storage.bucket_name
    DB_HOST       = module.database.address
    DB_NAME       = module.database.db_name
    DB_SECRET_ARN = module.database.secret_arn
  }

  load_balanced         = true
  container_port        = 8000
  target_group_arn      = module.alb.target_group_arn
  alb_security_group_id = module.alb.alb_security_group_id

  min_count  = 2
  max_count  = 6
  cpu_target = 60
}

data "aws_ecr_repository" "worker" {
  name = "invoiceflow-worker"
}

module "storage" {
  source        = "../../modules/storage"
  name          = "invoiceflow-prod"
  force_destroy = var.allow_destroy
}

module "worker" {
  source        = "../../modules/ecs-service"
  name          = "invoiceflow-prod-worker"
  cluster_arn   = aws_ecs_cluster.this.arn
  image         = "${data.aws_ecr_repository.worker.repository_url}:${var.image_tag}"
  desired_count = 2

  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  environment = {
    AWS_REGION    = "eu-central-1"
    QUEUE_URL     = module.storage.queue_url
    BUCKET_NAME   = module.storage.bucket_name
    DB_HOST       = module.database.address
    DB_NAME       = module.database.db_name
    DB_SECRET_ARN = module.database.secret_arn
  }

  load_balanced = false

  min_count        = 2
  max_count        = 10
  scale_queue_name = module.storage.queue_name
}

module "database" {
  source     = "../../modules/database"
  name       = "invoiceflow-prod"
  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  allowed_security_groups = {
    api    = module.api.security_group_id
    worker = module.worker.security_group_id
  }

  multi_az              = true
  backup_retention_days = 1
  deletion_protection   = !var.allow_destroy
  skip_final_snapshot   = var.allow_destroy
}

data "aws_iam_policy_document" "api_task" {
  # Customers upload with URLs the API signs, so the API needs PutObject
  statement {
    sid       = "SignUploadUrls"
    actions   = ["s3:PutObject"]
    resources = ["${module.storage.bucket_arn}/uploads/*"]
  }

  # ...and download reports with URLs the API signs
  statement {
    sid       = "SignReportUrls"
    actions   = ["s3:GetObject"]
    resources = ["${module.storage.bucket_arn}/reports/*"]
  }

  # Read the database password
  statement {
    sid       = "ReadDbSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [module.database.secret_arn]
  }
}

resource "aws_iam_role_policy" "api_task" {
  name   = "app-access"
  role   = module.api.task_role_name
  policy = data.aws_iam_policy_document.api_task.json
}

data "aws_iam_policy_document" "worker_task" {
  statement {
    sid       = "ConsumeJobs"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [module.storage.queue_arn]
  }

  statement {
    sid       = "ReadUploads"
    actions   = ["s3:GetObject"]
    resources = ["${module.storage.bucket_arn}/uploads/*"]
  }

  statement {
    sid       = "WriteReports"
    actions   = ["s3:PutObject"]
    resources = ["${module.storage.bucket_arn}/reports/*"]
  }

  statement {
    sid       = "ReadDbSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [module.database.secret_arn]
  }
}

resource "aws_iam_role_policy" "worker_task" {
  name   = "app-access"
  role   = module.worker.task_role_name
  policy = data.aws_iam_policy_document.worker_task.json
}

data "aws_sns_topic" "alerts" {
  name = "invoiceflow-alerts"
}

module "monitoring" {
  source                  = "../../modules/monitoring"
  name                    = "invoiceflow-prod"
  topic_arn               = data.aws_sns_topic.alerts.arn
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  queue_name              = module.storage.queue_name
  dlq_name                = module.storage.dlq_name

  cluster_name        = aws_ecs_cluster.this.name
  api_service_name    = module.api.service_name
  worker_service_name = module.worker.service_name
  db_identifier       = module.database.identifier
}
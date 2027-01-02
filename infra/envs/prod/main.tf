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

  deletion_protection = !var.allow_destroy

  services = {
    for name in local.public_services : name => {
      port              = local.services[name].port
      health_check_path = try(local.services[name].health_check_path, "/health")
    }
  }
  default_service = "api"
}

resource "aws_ecs_cluster" "this" {
  name = "invoiceflow-prod"
}

# --- Services: one entry per service in services.yaml ---
locals {
  services = yamldecode(file("${path.module}/services.yaml"))

  # Environment variables the platform hands each service, based on what it may access
  service_env = {
    for name, svc in local.services : name => merge(
      { AWS_REGION = "eu-central-1" },
      try(svc.access.database, false) ? {
        DB_HOST       = module.database.address
        DB_NAME       = module.database.db_name
        DB_SECRET_ARN = module.database.secret_arn
      } : {},
      anytrue([for item in ["s3_sign_uploads", "s3_sign_reports", "s3_read_uploads", "s3_write_reports"] : try(svc.access[item], false)]) ? {
        BUCKET_NAME = module.storage.bucket_name
      } : {},
      try(svc.access.consume_jobs, false) ? {
        QUEUE_URL = module.storage.queue_url
      } : {},
    )
  }

  public_services = [for name, svc in local.services : name if try(svc.public, false)]
}

# Guardrails: checked on every plan, so a bad services.yaml fails early with a clear message
resource "terraform_data" "guardrails" {
  lifecycle {
    precondition {
      condition     = alltrue([for name in local.public_services : try(local.services[name].port, null) != null])
      error_message = "Every public service needs a port in services.yaml."
    }
    # An empty map is only expected from the destroy workflows
    precondition {
      condition     = length(var.image_tags) == 0 || alltrue([for name in keys(local.services) : contains(keys(var.image_tags), name)])
      error_message = "The pipeline must pass an image tag for every service in services.yaml."
    }
  }
}

# The image address is predictable, so it is built instead of looked up.
# A lookup would fail in a pull request's plan for a brand-new service,
# because its repository is only created when infra/shared is applied.
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${data.aws_region.current.name}.amazonaws.com"

  # Created in bootstrap/github-oidc, applied by hand. Every role the pipeline creates carries it.
  workload_boundary = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/invoiceflow-workload-boundary"
}

module "service" {
  source   = "../../modules/ecs-service"
  for_each = local.services

  name        = "invoiceflow-prod-${each.key}"
  cluster_arn = aws_ecs_cluster.this.arn

  permissions_boundary = local.workload_boundary

  image         = "${local.registry}/invoiceflow-${each.key}:${try(var.image_tags[each.key], "none")}"
  desired_count = try(each.value.desired_count, 1)

  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  environment = local.service_env[each.key]

  load_balanced         = try(each.value.public, false)
  container_port        = try(each.value.port, null)
  target_group_arn      = try(each.value.public, false) ? module.alb.target_group_arns[each.key] : null
  alb_security_group_id = try(each.value.public, false) ? module.alb.alb_security_group_id : null

  min_count        = try(each.value.min_count, null)
  max_count        = try(each.value.max_count, null)
  cpu_target       = try(each.value.cpu_target, null)
  scale_queue_name = try(each.value.scale_on, null) == "jobs_queue" ? module.storage.queue_name : null
}

module "access" {
  source   = "../../modules/service-access"
  for_each = local.services

  role_name     = module.service[each.key].task_role_name
  access        = try(each.value.access, {})
  bucket_arn    = module.storage.bucket_arn
  queue_arn     = module.storage.queue_arn
  db_secret_arn = module.database.secret_arn
}

# The API and the worker used to be written out by hand. These tell OpenTofu
# they are the same resources under new names, so nothing is destroyed.
moved {
  from = module.api
  to   = module.service["api"]
}

moved {
  from = module.worker
  to   = module.service["worker"]
}

moved {
  from = aws_iam_role_policy.api_task
  to   = module.access["api"].aws_iam_role_policy.this[0]
}

moved {
  from = aws_iam_role_policy.worker_task
  to   = module.access["worker"].aws_iam_role_policy.this[0]
}

module "storage" {
  source        = "../../modules/storage"
  name          = "invoiceflow-prod"
  force_destroy = var.allow_destroy
}

module "database" {
  source     = "../../modules/database"
  name       = "invoiceflow-prod"
  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  allowed_security_groups = {
    for name, svc in local.services : name => module.service[name].security_group_id
    if try(svc.access.database, false)
  }

  multi_az              = true
  backup_retention_days = 1
  deletion_protection   = !var.allow_destroy
  skip_final_snapshot   = var.allow_destroy
}

data "aws_sns_topic" "alerts" {
  name = "invoiceflow-alerts"
}

module "monitoring" {
  source                  = "../../modules/monitoring"
  name                    = "invoiceflow-prod"
  topic_arn               = data.aws_sns_topic.alerts.arn
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffixes["api"]
  queue_name              = module.storage.queue_name
  dlq_name                = module.storage.dlq_name

  cluster_name        = aws_ecs_cluster.this.name
  api_service_name    = module.service["api"].service_name
  worker_service_name = module.service["worker"].service_name
  db_identifier       = module.database.identifier
}
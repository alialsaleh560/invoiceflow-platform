module "network" {
  source             = "../../modules/network"
  name               = "invoiceflow-dev"
  cidr               = "10.30.0.0/16"
  az_count           = 2
  single_nat_gateway = true
}

data "aws_route53_zone" "this" {
  name = "invoiceflow.alialsaleh-cloud.com"
}

module "alb" {
  source            = "../../modules/alb"
  name              = "invoiceflow-dev"
  vpc_id            = module.network.vpc_id
  vpc_cidr          = module.network.vpc_cidr
  public_subnet_ids = module.network.public_subnet_ids
  domain_name       = "dev.invoiceflow.alialsaleh-cloud.com"
  zone_id           = data.aws_route53_zone.this.zone_id
}

resource "aws_ecs_cluster" "this" {
  name = "invoiceflow-dev"
}

data "aws_ecr_repository" "api" {
  name = "invoiceflow-api"
}

module "api" {
  source        = "../../modules/ecs-service"
  name          = "invoiceflow-dev-api"
  cluster_arn   = aws_ecs_cluster.this.arn
  image         = "${data.aws_ecr_repository.api.repository_url}:${var.api_image_tag}"
  desired_count = 2

  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  environment = {
    AWS_REGION = "eu-central-1"
  }

  load_balanced         = true
  container_port        = 8000
  target_group_arn      = module.alb.target_group_arn
  alb_security_group_id = module.alb.alb_security_group_id
}

module "storage" {
  source        = "../../modules/storage"
  name          = "invoiceflow-dev"
  force_destroy = true
}

module "database" {
  source     = "../../modules/database"
  name       = "invoiceflow-dev"
  vpc_id     = module.network.vpc_id
  subnet_ids = module.network.private_subnet_ids

  allowed_security_groups = {
    api = module.api.security_group_id
  }

  # -----------Dev only--
  backup_retention_days = 1
  deletion_protection   = false
  skip_final_snapshot   = true
}
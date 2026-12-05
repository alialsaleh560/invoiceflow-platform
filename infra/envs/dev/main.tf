module "network" {
  source = "../../modules/network"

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
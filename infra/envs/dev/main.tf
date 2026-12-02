module "network" {
  source = "../../modules/network"

  name               = "invoiceflow-dev"
  cidr               = "10.30.0.0/16"
  az_count           = 2
  single_nat_gateway = true
}
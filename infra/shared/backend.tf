terraform {
  backend "s3" {
    bucket       = "tfstate-482112969377-euc1"
    key          = "invoiceflow/shared.tfstate"
    region       = "eu-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

provider "aws" {
  region = "eu-central-1"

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
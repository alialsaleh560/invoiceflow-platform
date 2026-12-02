variable "name" {
  description = "Prefix for resource names, e.g. invoiceflow-dev"
  type        = string
}

variable "cidr" {
  description = "VPC range"
  type        = string
}

variable "az_count" {
  description = "How many availability zones to use"
  type        = number
  default     = 2
}

variable "single_nat_gateway" {
  description = "true = one NAT for all AZs (cheaper), false = one per AZ (resilient)"
  type        = bool
}
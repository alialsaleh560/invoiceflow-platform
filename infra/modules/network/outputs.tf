output "vpc_id" {
  description = "get VPC id"
  value       = module.vpc.vpc_id
}

output "vpc_cidr" {
  description = "get VPC cidr range"
  value       = module.vpc.vpc_cidr_block
}

output "public_subnet_ids" {
  description = "IDs of the public subnets"
  value       = module.vpc.public_subnets
}

output "private_subnet_ids" {
  description = "IDs of the private subnets"
  value       = module.vpc.private_subnets
}
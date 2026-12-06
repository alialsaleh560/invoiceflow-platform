variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "Private subnets, at least 2 AZs"
  type        = list(string)
}

variable "allowed_security_groups" {
  description = "Security groups allowed to connect, e.g. { api = sg-..., worker = sg-... }"
  type        = map(string)
}

variable "db_name" {
  type    = string
  default = "invoiceflow"
}

variable "engine_version" {
  type    = string
  default = "16"
}

variable "instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "multi_az" {
  type    = bool
  default = false
}

variable "backup_retention_days" {
  type    = number
  default = 7
}

variable "deletion_protection" {
  type    = bool
  default = true
}

variable "skip_final_snapshot" {
  type    = bool
  default = false
}
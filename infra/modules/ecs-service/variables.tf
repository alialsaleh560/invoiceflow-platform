variable "name" {
  description = "e.g. invoiceflow-dev-api"
  type        = string
}

variable "cluster_arn" {
  type = string
}

variable "image" {
  description = "Full image URI with tag"
  type        = string
}

variable "cpu" {
  type    = number
  default = 256
}

variable "memory" {
  type    = number
  default = 512
}

variable "desired_count" {
  type    = number
  default = 1
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "environment" {
  description = "Plain environment variables for the container"
  type        = map(string)
  default     = {}
}

variable "log_retention_days" {
  type    = number
  default = 14
}

# Only for services behind the ALB (the API). The worker leaves these null.
variable "container_port" {
  type    = number
  default = null
}

variable "target_group_arn" {
  type    = string
  default = null
}

variable "alb_security_group_id" {
  type    = string
  default = null
}

variable "load_balanced" {
  description = "true for services behind the ALB"
  type        = bool
  default     = false
}
# --- Autoscaling (optional: leave max_count null to turn it off) ---
variable "min_count" {
  type    = number
  default = null
}

variable "max_count" {
  type    = number
  default = null
}

variable "cpu_target" {
  description = "Keep average CPU around this percent (API)"
  type        = number
  default     = null
}

variable "scale_queue_name" {
  description = "Scale on this SQS queue's backlog (worker)"
  type        = string
  default     = null
}

variable "permissions_boundary" {
  description = "ARN of the boundary both roles carry: the most they can ever do (created in the bootstrap)"
  type        = string
}

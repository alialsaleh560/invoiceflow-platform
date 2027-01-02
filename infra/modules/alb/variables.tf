variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "domain_name" {
  description = "The environment's domain, for example dev.invoiceflow.alialsaleh-cloud.com"
  type        = string
}

variable "services" {
  description = "Public services from services.yaml: name => { port, health_check_path }"
  type = map(object({
    port              = number
    health_check_path = string
  }))
}

variable "default_service" {
  description = "Service that also answers on the bare domain, so old clients keep working"
  type        = string
}

variable "zone_id" {
  type = string
}

variable "deletion_protection" {
  description = "Stop the load balancer from being deleted. On in prod, off in dev."
  type        = bool
  default     = false
}

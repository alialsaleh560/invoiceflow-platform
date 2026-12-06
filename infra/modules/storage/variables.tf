variable "name" {
  description = "e.g. invoiceflow-dev"
  type        = string
}

variable "force_destroy" {
  description = "Allow deleting the bucket even if it has files. Only for dev."
  type        = bool
  default     = false
}

variable "upload_expiration_days" {
  type    = number
  default = 30
}
variable "role_name" {
  description = "The task role that gets the permissions"
  type        = string
}

variable "access" {
  description = "Menu items from services.yaml, for example { database = true, consume_jobs = true }"
  type        = any
  default     = {}
}

variable "bucket_arn" {
  type = string
}

variable "queue_arn" {
  type = string
}

variable "db_secret_arn" {
  type = string
}

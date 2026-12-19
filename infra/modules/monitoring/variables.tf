variable "name" {
  type = string
}

variable "alert_email" {
  description = "Where alerts go. Null means no email subscription."
  type        = string
  default     = null
  sensitive   = true
}

variable "alb_arn_suffix" {
  type = string
}

variable "target_group_arn_suffix" {
  type = string
}

variable "queue_name" {
  type = string
}

variable "dlq_name" {
  type = string
}
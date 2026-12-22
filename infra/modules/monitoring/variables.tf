variable "name" {
  type = string
}

variable "topic_arn" {
  description = "SNS topic the alarms send to"
  type        = string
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
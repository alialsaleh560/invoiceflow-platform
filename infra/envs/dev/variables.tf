variable "image_tags" {
  description = "Image tag per service: the last commit that changed app/<name>. Set by the pipeline."
  type        = map(string)
  default     = {}
}

variable "alert_email" {
  type      = string
  default   = null
  sensitive = true
}
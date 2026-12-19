variable "image_tag" {
  description = "Commit SHA of the images to deploy. Set by the pipeline."
  type        = string
}

variable "alert_email" {
  type      = string
  default   = null
  sensitive = true
}
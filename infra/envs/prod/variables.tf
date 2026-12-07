variable "image_tag" {
  description = "Commit SHA of the images to deploy. Set by the pipeline."
  type        = string
}

variable "allow_destroy" {
  description = "Only true when tearing prod down on purpose"
  type        = bool
  default     = false
}
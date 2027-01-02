variable "image_tags" {
  description = "Image tag per service: the last commit that changed app/<name>. Set by the pipeline."
  type        = map(string)
  default     = {}
}

variable "allow_destroy" {
  description = "Only true when tearing prod down on purpose"
  type        = bool
  default     = false
}
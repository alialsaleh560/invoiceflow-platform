variable "api_image_tag" {
  description = "Commit SHA of the API image in ECR"
  type        = string
}


variable "worker_image_tag" {
  description = "Commit SHA of the worker image in ECR"
  type        = string
}
output "bucket_name" {
  value = aws_s3_bucket.files.bucket
}

output "bucket_arn" {
  value = aws_s3_bucket.files.arn
}

output "queue_url" {
  value = aws_sqs_queue.jobs.id
}

output "queue_arn" {
  value = aws_sqs_queue.jobs.arn
}

output "dlq_name" {
  value = aws_sqs_queue.dlq.name
}

output "queue_name" {
  value = aws_sqs_queue.jobs.name
}
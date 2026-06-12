output "primary_bucket" {
  description = "Name of the primary bucket. Upload with: aws s3 cp file s3://<name>/orders/file"
  value       = aws_s3_bucket.primary.id
}

output "primary_bucket_arn" {
  description = "ARN of the primary bucket."
  value       = aws_s3_bucket.primary.arn
}

output "lifecycle_rule_ids" {
  description = "IDs of the lifecycle rules applied to the primary bucket."
  value       = [for r in aws_s3_bucket_lifecycle_configuration.primary.rule : r.id]
}

output "replica_bucket" {
  description = "Name of the replica bucket (empty unless enable_replication = true)."
  value       = var.enable_replication ? aws_s3_bucket.replica[0].id : ""
}

output "locked_bucket" {
  description = "Name of the WORM bucket (empty unless enable_object_lock_demo = true)."
  value       = var.enable_object_lock_demo ? aws_s3_bucket.locked[0].id : ""
}

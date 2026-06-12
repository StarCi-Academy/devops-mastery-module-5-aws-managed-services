output "table_name" {
  description = "DynamoDB table name. Pass to the aws dynamodb / boto3 calls in the lab."
  value       = aws_dynamodb_table.ecommerce.name
}

output "table_arn" {
  description = "DynamoDB table ARN (arn:aws:dynamodb:...:table/...)."
  value       = aws_dynamodb_table.ecommerce.arn
}

output "table_stream_arn" {
  description = "Stream ARN — empty unless stream_enabled = true. A Lambda CDC consumer subscribes to this."
  value       = aws_dynamodb_table.ecommerce.stream_arn
}

output "gsi1_name" {
  description = "Name of the secondary index serving the orders-by-status access pattern."
  value       = "GSI1"
}

output "dax_cluster_endpoint" {
  description = "DAX cluster endpoint host:port (empty unless enable_dax = true). Point the amazondax client at this."
  value       = var.enable_dax ? aws_dax_cluster.this[0].cluster_address : ""
}

output "dax_configuration_endpoint" {
  description = "DAX discovery endpoint used by the client SDK to find all nodes (empty unless enable_dax = true)."
  value       = var.enable_dax ? aws_dax_cluster.this[0].configuration_endpoint : ""
}

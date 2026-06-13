output "orders_queue_url" {
  description = "URL of the main orders queue. Pass to aws sqs send-message / receive-message in the lab."
  value       = aws_sqs_queue.orders.id
}

output "orders_queue_arn" {
  description = "ARN of the main orders queue (arn:aws:sqs:...:...:5-sqs-and-sns-messaging-orders)."
  value       = aws_sqs_queue.orders.arn
}

output "orders_dlq_url" {
  description = "URL of the Dead-Letter Queue. Messages that fail max_receive_count times land here."
  value       = aws_sqs_queue.orders_dlq.id
}

output "analytics_queue_url" {
  description = "URL of the analytics queue — the second SNS fan-out subscriber."
  value       = aws_sqs_queue.analytics.id
}

output "topic_arn" {
  description = "ARN of the SNS order-events topic. Publish to this to fan out to both SQS queues."
  value       = aws_sns_topic.order_events.arn
}

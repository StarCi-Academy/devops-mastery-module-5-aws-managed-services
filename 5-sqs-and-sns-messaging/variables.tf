variable "aws_region" {
  description = "AWS region for every resource in this lesson. SQS and SNS are regional services — the queues, the topic and its subscriptions all live in this region."
  type        = string
  default     = "us-east-1"
}

variable "lesson_slug" {
  description = "Slug used to tag and name resources so the cleanup sweep can find them. Keep it stable across apply/destroy."
  type        = string
  default     = "5-sqs-and-sns-messaging"
}

variable "student" {
  description = "GitHub username of the student. Tagged on every resource for multi-tenant cost attribution in the shared academy account."
  type        = string
  default     = "local"
}

variable "max_receive_count" {
  description = "How many times SQS delivers a message before the redrive_policy moves it to the Dead-Letter Queue. Lower = faster give-up on a poison message; higher = more retries for transient failures."
  type        = number
  default     = 3

  validation {
    condition     = var.max_receive_count >= 1 && var.max_receive_count <= 1000
    error_message = "max_receive_count must be between 1 and 1000."
  }
}

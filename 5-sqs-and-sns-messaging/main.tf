locals {
  common_tags = {
    Lesson  = var.lesson_slug
    Student = var.student
    Course  = "devops-mastery"
    Module  = "4-aws-managed-services"
  }
}

# ---------------------------------------------------------------------------
# SQS — message queues decoupling producer from consumer. The main queue is a
# Standard queue (at-least-once, best-effort order, high throughput). Messages
# that fail processing maxReceiveCount times are routed to a Dead-Letter Queue.
# ---------------------------------------------------------------------------

# Dead-Letter Queue: holds messages the main queue could not process after
# maxReceiveCount delivery attempts, so a poison message never blocks the queue.
resource "aws_sqs_queue" "orders_dlq" {
  name = "${var.lesson_slug}-orders-dlq"

  # Keep failed messages long enough to inspect them (14 days is the max).
  message_retention_seconds = 1209600

  sqs_managed_sse_enabled = true

  tags = {
    Name = "${var.lesson_slug}-orders-dlq"
  }
}

# Main work queue. A Standard queue gives high throughput and at-least-once
# delivery; consumers must therefore be idempotent.
resource "aws_sqs_queue" "orders" {
  name = "${var.lesson_slug}-orders"

  # visibility_timeout_seconds hides a message from other consumers after a
  # receive, giving one consumer time to process and delete it. Too short =
  # double processing; too long = slow retry on a crashed consumer.
  visibility_timeout_seconds = 30

  # message_retention_seconds keeps an undelivered message in the queue before
  # SQS drops it (default 4 days; here 1 day).
  message_retention_seconds = 86400

  # receive_wait_time_seconds > 0 turns on long polling: a ReceiveMessage call
  # waits up to N seconds for a message instead of returning empty immediately,
  # cutting empty receives and API cost.
  receive_wait_time_seconds = 10

  # redrive_policy wires this queue to the DLQ: after maxReceiveCount failed
  # receives of the same message, SQS moves it to deadLetterTargetArn.
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.orders_dlq.arn
    maxReceiveCount     = var.max_receive_count
  })

  sqs_managed_sse_enabled = true

  tags = {
    Name = "${var.lesson_slug}-orders"
  }
}

# Second subscriber queue for the SNS fan-out: the analytics service reads the
# SAME events independently of the orders worker.
resource "aws_sqs_queue" "analytics" {
  name = "${var.lesson_slug}-analytics"

  visibility_timeout_seconds = 30
  message_retention_seconds  = 86400
  receive_wait_time_seconds  = 10

  sqs_managed_sse_enabled = true

  tags = {
    Name = "${var.lesson_slug}-analytics"
  }
}

# ---------------------------------------------------------------------------
# SNS — a pub/sub topic that fans a single published message out to N
# subscribers. Here one topic delivers every order event to BOTH SQS queues.
# ---------------------------------------------------------------------------
resource "aws_sns_topic" "order_events" {
  name = "${var.lesson_slug}-order-events"

  tags = {
    Name = "${var.lesson_slug}-order-events"
  }
}

# Subscribe the orders queue to the topic. raw_message_delivery = true forwards
# the bare message body (no SNS JSON envelope) so the consumer reads it directly.
resource "aws_sns_topic_subscription" "orders" {
  topic_arn            = aws_sns_topic.order_events.arn
  protocol             = "sqs"
  endpoint             = aws_sqs_queue.orders.arn
  raw_message_delivery = true
}

# Subscribe the analytics queue with a filter_policy: SNS only delivers a
# message to this subscription when the message attribute event_type matches.
resource "aws_sns_topic_subscription" "analytics" {
  topic_arn            = aws_sns_topic.order_events.arn
  protocol             = "sqs"
  endpoint             = aws_sqs_queue.analytics.arn
  raw_message_delivery = true

  # Only "order_created" / "order_paid" events reach analytics; SNS evaluates
  # the policy against the message attributes and drops non-matching messages.
  filter_policy = jsonencode({
    event_type = ["order_created", "order_paid"]
  })
}

# ---------------------------------------------------------------------------
# Queue policies — by default an SQS queue rejects messages from SNS. Each
# queue needs a resource policy allowing the sns.amazonaws.com principal to
# SendMessage, scoped by SourceArn to THIS topic only (the security crux).
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "orders_allow_sns" {
  statement {
    sid       = "AllowSNSToOrders"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.orders.arn]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_sns_topic.order_events.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "orders" {
  queue_url = aws_sqs_queue.orders.id
  policy    = data.aws_iam_policy_document.orders_allow_sns.json
}

data "aws_iam_policy_document" "analytics_allow_sns" {
  statement {
    sid       = "AllowSNSToAnalytics"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.analytics.arn]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_sns_topic.order_events.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "analytics" {
  queue_url = aws_sqs_queue.analytics.id
  policy    = data.aws_iam_policy_document.analytics_allow_sns.json
}

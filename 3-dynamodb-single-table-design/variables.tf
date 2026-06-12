variable "aws_region" {
  description = "AWS region for every resource in this lesson. DynamoDB is a regional service — the table, its GSIs and the DAX cluster all live in this region."
  type        = string
  default     = "us-east-1"
}

variable "lesson_slug" {
  description = "Slug used to tag and name resources so the cleanup sweep can find them. Keep it stable across apply/destroy."
  type        = string
  default     = "3-dynamodb-single-table-design"
}

variable "student" {
  description = "GitHub username of the student. Tagged on every resource for multi-tenant cost attribution in the shared academy account."
  type        = string
  default     = "local"
}

variable "billing_mode" {
  description = "DynamoDB capacity model: PAY_PER_REQUEST (on-demand, no capacity planning) or PROVISIONED (set read/write capacity, ~60% cheaper for steady load)."
  type        = string
  default     = "PAY_PER_REQUEST"

  validation {
    condition     = contains(["PAY_PER_REQUEST", "PROVISIONED"], var.billing_mode)
    error_message = "billing_mode must be PAY_PER_REQUEST or PROVISIONED."
  }
}

variable "enable_dax" {
  description = "Whether to create the DAX cluster + subnet group + IAM role. Off by default — DAX has NO free tier and bills per node-hour even when idle."
  type        = bool
  default     = false
}

variable "dax_node_type" {
  description = "DAX node instance type. dax.t3.small is the smallest (~0.04 USD/h). Larger types (dax.r5.large+) add memory for bigger hot working sets."
  type        = string
  default     = "dax.t3.small"
}

variable "dax_replication_factor" {
  description = "Number of nodes in the DAX cluster. 1 = single node (cheapest, no HA); 3 = one primary + two replicas across AZs for high availability."
  type        = number
  default     = 1
}

variable "vpc_id" {
  description = "VPC where the DAX cluster nodes (ENIs) are created. Leave empty to use the account's default VPC. DAX is in-VPC only — never internet-facing."
  type        = string
  default     = ""
}

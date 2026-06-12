variable "aws_region" {
  description = "AWS region for every resource in this lesson. EFS and FSx are regional services — mount targets live in the subnets of this region's VPC."
  type        = string
  default     = "us-east-1"
}

variable "lesson_slug" {
  description = "Slug used to tag and name resources so the cleanup sweep can find them. Keep it stable across apply/destroy."
  type        = string
  default     = "1-efs-fsx-shared-file-systems"
}

variable "student" {
  description = "GitHub username of the student. Tagged on every resource for multi-tenant cost attribution in the shared academy account."
  type        = string
  default     = "local"
}

variable "vpc_id" {
  description = "VPC where the EFS mount targets and FSx network interfaces are created. Leave empty to use the account's default VPC."
  type        = string
  default     = ""
}

variable "enable_fsx_lustre" {
  description = "Whether to create the FSx for Lustre file system. Off by default — Lustre has a 1200 GiB minimum and is NOT free-tier (~168 USD/month)."
  type        = bool
  default     = false
}

variable "enable_fsx_openzfs" {
  description = "Whether to create the FSx for OpenZFS file system. Off by default — OpenZFS is NOT free-tier and bills per provisioned throughput."
  type        = bool
  default     = false
}

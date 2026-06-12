variable "aws_region" {
  description = "Region of the primary bucket. S3 buckets are regional — the lifecycle and versioning resources live here."
  type        = string
  default     = "us-east-1"
}

variable "replica_region" {
  description = "Region of the replica bucket. Cross-region replication requires a destination in a different region from the source."
  type        = string
  default     = "eu-west-1"
}

variable "lesson_slug" {
  description = "Slug used to tag and name resources so the cleanup sweep can find them. Keep it stable across apply/destroy."
  type        = string
  default     = "0-s3-storage-classes-and-lifecycle"
}

variable "student" {
  description = "GitHub username of the student. Tagged on every resource for multi-tenant cost attribution in the shared academy account."
  type        = string
  default     = "local"
}

variable "bucket_suffix" {
  description = "Random suffix appended to bucket names so they are globally unique. S3 bucket names share one global namespace."
  type        = string
  default     = "changeme"
}

variable "enable_replication" {
  description = "Whether to create the replica bucket + IAM role + replication rule. Off by default — CRR bills inter-region data transfer + replica storage."
  type        = bool
  default     = false
}

variable "enable_object_lock_demo" {
  description = "Whether to create the WORM bucket with Object Lock in COMPLIANCE mode. Off by default — locked objects CANNOT be deleted until retention expires, not even by root."
  type        = bool
  default     = false
}

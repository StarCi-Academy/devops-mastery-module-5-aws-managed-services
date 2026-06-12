variable "aws_region" {
  description = "AWS region to deploy resources into; us-east-1 covers free-tier db.t4g.micro."
  type        = string
  default     = "us-east-1"
}

variable "rds_engine_version" {
  description = "PostgreSQL engine version for RDS instance."
  type        = string
  default     = "16.4"
}

variable "aurora_engine_version" {
  description = "Aurora PostgreSQL engine version."
  type        = string
  default     = "16.4"
}

variable "lesson_slug" {
  description = "Unique slug for the lesson; used in resource naming and cost-tag filtering."
  type        = string
  default     = "2-rds-and-aurora-mysql-postgres"
}

variable "student" {
  description = "GitHub username of the student running the lab; scopes resource names per learner."
  type        = string
  default     = "student"
}

variable "db_password" {
  description = "Master password for both RDS and Aurora instances; pass via -var flag, never commit."
  type        = string
  sensitive   = true
}

variable "vpc_id" {
  description = "VPC ID to deploy DB resources into; defaults to empty (module will use default VPC via data source)."
  type        = string
  default     = ""
}

variable "rds_instance_class" {
  description = "RDS instance class; db.t4g.micro is free-tier eligible for the first 12 months."
  type        = string
  default     = "db.t4g.micro"
}

variable "aurora_min_capacity" {
  description = "Aurora Serverless v2 minimum ACU; 0.5 is the hard floor — minimum billable unit."
  type        = number
  default     = 0.5
}

variable "aurora_max_capacity" {
  description = "Aurora Serverless v2 maximum ACU; capped at 4.0 for the lab to limit cost."
  type        = number
  default     = 4.0
}

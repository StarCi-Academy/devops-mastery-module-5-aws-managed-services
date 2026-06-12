variable "aws_region" {
  description = "AWS region for every resource in this lesson. All three managed services (ElastiCache, OpenSearch, MSK) are regional — they must live in the same region as the bastion EC2 to avoid cross-region latency and data-transfer charges."
  type        = string
  default     = "us-east-1"
}

variable "lesson_slug" {
  description = "Slug used to tag and name resources so the cleanup sweep can find them by tag. Keep it stable across apply/destroy to avoid orphaned resources with mismatched tags."
  type        = string
  default     = "4-elasticache-opensearch-msk"
}

variable "student" {
  description = "GitHub username of the student. Tagged on every resource for multi-tenant cost attribution in the shared academy account — each student's bill is isolatable via Cost Explorer tag filter."
  type        = string
  default     = "local"
}

variable "vpc_cidr" {
  description = "CIDR block for the dedicated lesson VPC. A /16 gives enough room for multiple private subnets across AZs without wasting address space beyond what the lesson needs."
  type        = string
  default     = "10.10.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "List of CIDR blocks for private subnets, one per Availability Zone. MSK requires at least 3 AZs for its 3-broker cluster; ElastiCache multi-AZ needs at least 2. Using 3 subnets satisfies all three managed services."
  type        = list(string)
  default     = ["10.10.1.0/24", "10.10.2.0/24", "10.10.3.0/24"]
}

variable "public_subnet_cidr" {
  description = "CIDR for the single public subnet hosting the bastion EC2. The bastion is the only resource that needs a public IP — all managed services stay in private subnets."
  type        = string
  default     = "10.10.0.0/24"
}

variable "bastion_key_name" {
  description = "Name of an existing EC2 key pair for SSH access to the bastion. Must exist in the target region before apply. Leave empty to skip key-pair attachment (you will not be able to SSH in)."
  type        = string
  default     = ""
}

variable "elasticache_node_type" {
  description = "ElastiCache node instance type. cache.t3.micro is the smallest billable node (~$0.017/h). No free tier for ElastiCache — every node-hour bills immediately."
  type        = string
  default     = "cache.t3.micro"
}

variable "redis_num_cache_clusters" {
  description = "Total node count in the replication group: 1 primary + N-1 replicas. Must be >= 2 to enable automatic_failover_enabled. Set to 3 (1 primary + 2 replicas) for the lesson to demonstrate failover across two replicas."
  type        = number
  default     = 3
}

variable "opensearch_instance_type" {
  description = "OpenSearch data node instance type. t3.small.search qualifies for the 750h/month free tier in the first 12 months. Larger types (m6g, r6g) are not free-tier eligible."
  type        = string
  default     = "t3.small.search"
}

variable "opensearch_version" {
  description = "OpenSearch engine version. 2.x is the actively-developed fork; 1.x is in maintenance mode. Upgrade is one-way — test on staging before bumping the version in production."
  type        = string
  default     = "OpenSearch_2.11"
}

variable "msk_instance_type" {
  description = "MSK broker instance type. kafka.t3.small is the cheapest (~$0.054/h per broker). For production throughput use kafka.m5.large or larger — t3 is throttled under sustained load."
  type        = string
  default     = "kafka.t3.small"
}

variable "kafka_version" {
  description = "Apache Kafka version for the MSK cluster. 3.6.0 is the latest LTS version that MSK supports. KRaft mode (no Zookeeper) is available from 3.6+ on MSK Serverless; provisioned clusters still use Zookeeper internally."
  type        = string
  default     = "3.6.0"
}

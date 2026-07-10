locals {
  common_tags = {
    Lesson  = var.lesson_slug
    Student = var.student
    Course  = "devops-mastery"
    Module  = "4-aws-managed-services"
  }
}

# ---------------------------------------------------------------------------
# Networking — VPC + subnets + IGW for the bastion
# ---------------------------------------------------------------------------

# Dedicated VPC isolates lesson resources from other lab VPCs in the account.
# Using a /16 CIDR to leave room for future private subnet expansion.
resource "aws_vpc" "lesson" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true # Required for OpenSearch VPC endpoint hostname resolution.
  enable_dns_hostnames = true # Bastion EC2 gets a DNS name for SSH access.

  tags = { Name = "${var.lesson_slug}-vpc" }
}

# Three private subnets, one per AZ. MSK requires subnets spanning ≥ 3 AZs.
# ElastiCache multi-AZ needs ≥ 2. Using all 3 for consistency.
resource "aws_subnet" "private" {
  count             = length(var.private_subnet_cidrs)
  vpc_id            = aws_vpc.lesson.id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = data.aws_availability_zones.available.names[count.index]

  tags = { Name = "${var.lesson_slug}-private-${count.index}" }
}

# Single public subnet for the bastion host. Kept small (/24 = 256 IPs).
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.lesson.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true # Bastion needs a public IP for SSH from the student's laptop.

  tags = { Name = "${var.lesson_slug}-public" }
}

# Internet gateway — required for bastion to reach the internet and for
# students to SSH in from their laptops.
resource "aws_internet_gateway" "lesson" {
  vpc_id = aws_vpc.lesson.id

  tags = { Name = "${var.lesson_slug}-igw" }
}

# Public route table: 0.0.0.0/0 → IGW so the bastion can reach the internet.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.lesson.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lesson.id
  }

  tags = { Name = "${var.lesson_slug}-rt-public" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

data "aws_availability_zones" "available" {
  state = "available"
}

# ---------------------------------------------------------------------------
# Security groups
# ---------------------------------------------------------------------------

# Bastion security group — SSH from anywhere (lesson only; production uses
# specific CIDR or a VPN bastion).
resource "aws_security_group" "bastion" {
  name        = "${var.lesson_slug}-bastion-sg"
  description = "Allow SSH inbound; all traffic outbound to reach managed service endpoints inside the VPC."
  vpc_id      = aws_vpc.lesson.id

  ingress {
    description = "SSH from anywhere. Acceptable for a short-lived lab bastion."
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound. Bastion needs to reach ElastiCache, OpenSearch, and MSK endpoints."
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.lesson_slug}-bastion-sg" }
}

# ElastiCache security group — Redis port 6379 from bastion only.
resource "aws_security_group" "cache" {
  name        = "${var.lesson_slug}-cache-sg"
  description = "Allow Redis traffic from the bastion host only. ElastiCache must not be internet-facing."
  vpc_id      = aws_vpc.lesson.id

  ingress {
    description     = "Redis port from bastion security group."
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  egress {
    description = "Allow all outbound (replication traffic between primary and replicas across AZs)."
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.lesson_slug}-cache-sg" }
}

# OpenSearch security group — HTTPS 443 from bastion only.
resource "aws_security_group" "opensearch" {
  name        = "${var.lesson_slug}-opensearch-sg"
  description = "Allow HTTPS traffic from the bastion. OpenSearch API is REST over HTTPS 443."
  vpc_id      = aws_vpc.lesson.id

  ingress {
    description     = "HTTPS from bastion security group."
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  egress {
    description = "Allow all outbound (node-to-node replication and shard balancing)."
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.lesson_slug}-opensearch-sg" }
}

# MSK security group — Kafka ports from bastion only.
resource "aws_security_group" "kafka" {
  name        = "${var.lesson_slug}-kafka-sg"
  description = "Allow Kafka ports from bastion. 9098 = SASL_SSL (IAM auth). 9092 = PLAINTEXT (not used in lesson). 2181 = Zookeeper (MSK-internal)."
  vpc_id      = aws_vpc.lesson.id

  ingress {
    description     = "MSK SASL_SSL port for IAM-authenticated clients."
    from_port       = 9098
    to_port         = 9098
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  ingress {
    description = "MSK broker-to-broker replication. Must be open within the security group itself."
    from_port   = 9098
    to_port     = 9098
    protocol    = "tcp"
    self        = true
  }

  egress {
    description = "Allow all outbound."
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.lesson_slug}-kafka-sg" }
}

# ---------------------------------------------------------------------------
# Bastion EC2 — pre-installed redis-cli + kafka-console-tools + jq
# ---------------------------------------------------------------------------

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical — official Ubuntu AMI owner.

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# IAM role for the bastion — needed so the EC2 instance can call MSK and
# ElastiCache APIs using the instance profile credential (no hardcoded keys).
resource "aws_iam_role" "bastion" {
  name = "${var.lesson_slug}-bastion-role-${var.student}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = { Name = "${var.lesson_slug}-bastion-role" }
}

# PowerUserAccess gives the bastion full access to service APIs during the lab.
# Production would scope this to the minimum required actions per service.
resource "aws_iam_role_policy_attachment" "bastion_power" {
  role       = aws_iam_role.bastion.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

resource "aws_iam_instance_profile" "bastion" {
  name = "${var.lesson_slug}-bastion-profile-${var.student}"
  role = aws_iam_role.bastion.name
}

resource "aws_instance" "bastion" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.bastion.id]
  iam_instance_profile   = aws_iam_instance_profile.bastion.name

  # key_name is optional — leave empty to skip SSH key attachment. Students
  # can also connect via AWS Systems Manager Session Manager without a key.
  key_name = var.bastion_key_name != "" ? var.bastion_key_name : null

  # user_data bootstraps the bastion with all lab tools on first boot so
  # students do not have to install anything manually after SSH-ing in.
  # Use HEREDOC with escaped dollar signs so Terraform does not try to
  # interpolate bash variables like $KAFKA_VER as Terraform references.
  user_data = <<-USERDATA
    #!/bin/bash
    set -e
    apt-get update -y
    apt-get install -y redis-tools jq curl wget openjdk-17-jdk unzip awscli

    # Download Kafka binary for console producer/consumer tools.
    # downloads.apache.org only mirrors current releases -- older versions like
    # 3.6.0 are pruned from the mirror network and only remain on the permanent
    # archive. Fall back to archive.apache.org so this survives mirror rotation.
    KAFKA_VER="3.6.0"
    SCALA_VER="2.13"
    wget -q "https://downloads.apache.org/kafka/$${KAFKA_VER}/kafka_$${SCALA_VER}-$${KAFKA_VER}.tgz" -O /tmp/kafka.tgz \
      || wget -q "https://archive.apache.org/dist/kafka/$${KAFKA_VER}/kafka_$${SCALA_VER}-$${KAFKA_VER}.tgz" -O /tmp/kafka.tgz
    tar -xzf /tmp/kafka.tgz -C /home/ubuntu/
    mv "/home/ubuntu/kafka_$${SCALA_VER}-$${KAFKA_VER}" /home/ubuntu/kafka
    chown -R ubuntu:ubuntu /home/ubuntu/kafka

    # Download MSK IAM authentication library.
    mkdir -p /home/ubuntu/kafka/libs
    wget -q https://github.com/aws/aws-msk-iam-auth/releases/download/v2.2.0/aws-msk-iam-auth-2.2.0-all.jar \
        -O /home/ubuntu/kafka/libs/aws-msk-iam-auth.jar
    chown ubuntu:ubuntu /home/ubuntu/kafka/libs/aws-msk-iam-auth.jar

    echo "Bastion bootstrap complete"
  USERDATA

  tags = { Name = "${var.lesson_slug}-bastion" }
}

# ---------------------------------------------------------------------------
# ElastiCache — Redis replication group (1 primary + 2 replicas)
# ---------------------------------------------------------------------------

# Subnet group tells ElastiCache which private subnets to place nodes in.
# Must span multiple AZs for multi_az_enabled = true to work.
resource "aws_elasticache_subnet_group" "lesson" {
  name        = "lesson-cache-subnet-${var.student}"
  description = "Private subnets for ElastiCache Redis replication group. Spanning 3 AZs so each node lands in a separate AZ."
  subnet_ids  = aws_subnet.private[*].id

  tags = { Name = "${var.lesson_slug}-cache-subnet" }
}

# aws_elasticache_replication_group — replication group (NOT cluster mode).
# Cluster mode (sharding) is separate: it uses num_node_groups +
# replicas_per_node_group for horizontal partitioning across multiple shards.
resource "aws_elasticache_replication_group" "lesson_redis" {
  replication_group_id = "lesson-redis-${var.student}"
  description          = "Redis replication group for lesson 4: 1 primary + 2 replicas. Demonstrates ElastiCache HA and sub-10s automatic failover."

  # engine = "redis" selects the Redis engine; the alternative is "valkey"
  # (AWS-managed Redis fork, available since ElastiCache 7.2).
  engine         = "redis"
  engine_version = "7.1" # 7.1 is the latest supported Redis version. Upgrade path: 6.x → 7.0 → 7.1 (not skip-version).

  # cache.t3.micro is the smallest billable node (~$0.017/h). No free tier for
  # ElastiCache — every node-hour is billed from the first second.
  node_type = var.elasticache_node_type

  # num_cache_clusters = 3 creates 1 primary + 2 replicas in a single shard.
  # This is NOT cluster mode — all data fits in the primary node's memory.
  # Cluster mode uses num_node_groups + replicas_per_node_group instead.
  num_cache_clusters = var.redis_num_cache_clusters

  # automatic_failover_enabled = true lets ElastiCache auto-promote a replica
  # when the primary fails. Required for multi_az_enabled = true. Sub-10s
  # promotion time — DNS CNAME for the primary endpoint flips to the new node.
  automatic_failover_enabled = true

  # multi_az_enabled places primary and replicas in separate AZs so an AZ
  # outage does not take down the whole replication group.
  multi_az_enabled = true

  port = 6379 # Standard Redis port. Clients connect to the primary endpoint on this port.

  # parameter_group_name controls engine-level settings (maxmemory-policy,
  # timeout, etc.). default.redis7 is AWS-managed with sensible defaults.
  # Create a custom group if you need to tune eviction policy or latency.
  parameter_group_name = "default.redis7"

  subnet_group_name  = aws_elasticache_subnet_group.lesson.name
  security_group_ids = [aws_security_group.cache.id]

  # transit_encryption_enabled = true enables TLS in-flight. Clients must
  # pass --tls to redis-cli. Can ONLY be enabled at creation — not patchable.
  # Required for PCI-DSS, HIPAA, SOC 2.
  transit_encryption_enabled = true

  # at_rest_encryption_enabled = true encrypts data on the underlying EBS
  # volumes using an AWS-managed KMS key (free). Can ONLY be enabled at
  # creation — not patchable after the group is created.
  at_rest_encryption_enabled = true

  # apply_immediately = true applies config changes (node type, parameter
  # group) without waiting for the next maintenance window. Set false in
  # production to avoid unexpected restarts during peak hours.
  apply_immediately = true

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# OpenSearch — managed domain (fork of Elasticsearch 7.10)
# ---------------------------------------------------------------------------

# aws_opensearch_domain provisions a fully-managed OpenSearch cluster.
# Each "domain" is an isolated cluster with its own endpoint, IAM policy,
# and storage — equivalent to a self-hosted Elasticsearch cluster.
resource "aws_opensearch_domain" "lesson" {
  domain_name    = "lesson-elasticache-os" # Domain name: 3-28 chars, lowercase alphanumeric + hyphens. Immutable.
  engine_version = var.opensearch_version  # "OpenSearch_2.11" — the OpenSearch fork. "Elasticsearch_7.10" would be the last ES version before the fork.

  # cluster_config defines the number and type of data/master nodes.
  cluster_config {
    # instance_type: t3.small.search qualifies for the 750h/month free tier.
    # Larger types (m6g.large.search, r6g.large.search) are needed for
    # production indexing throughput — t3 throttles under sustained load.
    instance_type  = var.opensearch_instance_type
    instance_count = 1 # Lab: 1 data node. Production HA: >= 3 data nodes + 3 dedicated master nodes.

    # dedicated_master_enabled = true adds dedicated master-eligible nodes that
    # do cluster management (shard allocation, node tracking) without serving
    # search/index requests. Required for production HA (set count to 3).
    dedicated_master_enabled = false # Lab-only: single data node, no master needed.

    # zone_awareness_enabled = true distributes nodes across AZs. Requires
    # instance_count to be a multiple of the number of AZs configured.
    zone_awareness_enabled = false # Disabled for single-node lab.
  }

  # ebs_options: OpenSearch nodes store index data on EBS volumes.
  # Unlike ElastiCache (RAM-based), OpenSearch indexes persist to disk.
  ebs_options {
    ebs_enabled = true
    volume_type = "gp3" # gp3 = $0.08/GB-month + configurable IOPS (default 3000) + throughput (125 MB/s). Better price/performance than gp2.
    volume_size = 10    # 10 GB is enough for the lab index. Increase for production (rule of thumb: 1.2× primary shard data size).
    iops        = 3000  # Minimum for gp3. Increase up to 16000 for write-heavy indexing workloads.
    throughput  = 125   # MB/s. Default gp3 baseline. Increase to 1000 MB/s for bulk indexing.
  }

  # vpc_options places the OpenSearch domain inside the VPC private subnets.
  # Once created inside a VPC, the domain cannot be moved to public access.
  # Use fine-grained access control + resource-based policy for public domains.
  vpc_options {
    subnet_ids         = [aws_subnet.private[0].id] # Lab: single AZ. Production: one subnet per AZ.
    security_group_ids = [aws_security_group.opensearch.id]
  }

  # encrypt_at_rest encrypts all data on EBS volumes with an AWS-managed KMS
  # key. Free. Enabled = true is the only secure configuration.
  encrypt_at_rest {
    enabled = true # Encrypts EBS index storage. Immutable after domain creation.
  }

  # node_to_node_encryption encrypts inter-node traffic in the cluster (shard
  # replication, coordinating-to-data node requests). Immutable after creation.
  node_to_node_encryption {
    enabled = true # Required for PCI-DSS, HIPAA, SOC 2 compliance.
  }

  # domain_endpoint_options controls TLS enforcement for the HTTPS endpoint.
  domain_endpoint_options {
    enforce_https       = true                         # Reject HTTP connections — all traffic must use HTTPS.
    tls_security_policy = "Policy-Min-TLS-1-2-2019-07" # Minimum TLS 1.2. Never accept TLS 1.0/1.1.
  }

  # advanced_security_options = fine-grained access control (FGAC).
  # When enabled, every request must be authenticated via IAM or internal
  # user db. internal_user_database_enabled allows username/password auth
  # in addition to IAM. Required for VPC domains where IAM-only auth is
  # preferred. Lab: enabled with anonymous access policy (public lab only).
  advanced_security_options {
    enabled                        = false # Lab-only: disabled so bastion curl works without SigV4 signing. Production: enable + IAM principal.
    internal_user_database_enabled = false
  }

  # access_policies defines the resource-based IAM policy controlling who can
  # make API calls to this domain. Open policy (* on *) is lab-only — any
  # IAM principal in the account (including the bastion IAM role) can hit the
  # endpoint. Production: narrow to specific IAM roles or use FGAC.
  access_policies = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "*" }
      Action    = "es:*"
      Resource  = "arn:aws:es:${var.aws_region}:*:domain/lesson-elasticache-os/*"
    }]
  })

  # log_publishing_options streams OpenSearch logs to CloudWatch Logs.
  # INDEX_SLOW_LOGS catch queries > 1s. SEARCH_SLOW_LOGS catch slow searches.
  # Useful for diagnosing shard hot spots and mapping inefficiencies.
  log_publishing_options {
    cloudwatch_log_group_arn = aws_cloudwatch_log_group.opensearch_slow_logs.arn
    log_type                 = "INDEX_SLOW_LOGS"
  }

  tags = local.common_tags
}

# CloudWatch log group for OpenSearch slow logs. Retained 7 days to keep costs low.
resource "aws_cloudwatch_log_group" "opensearch_slow_logs" {
  name              = "/aws/opensearch/${var.lesson_slug}/slow-logs"
  retention_in_days = 7 # 7 days is enough for lab debugging. Production: 30-90 days.

  tags = local.common_tags
}

# Grant OpenSearch permission to write logs to this CloudWatch log group.
resource "aws_cloudwatch_log_resource_policy" "opensearch" {
  policy_name = "${var.lesson_slug}-os-log-policy"

  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "es.amazonaws.com" }
      Action    = ["logs:PutLogEvents", "logs:CreateLogStream"]
      Resource  = "${aws_cloudwatch_log_group.opensearch_slow_logs.arn}:*"
    }]
  })
}

# ---------------------------------------------------------------------------
# MSK — managed Kafka cluster (3 brokers, IAM SASL, tiered storage)
# ---------------------------------------------------------------------------

# aws_msk_cluster provisions a provisioned MSK cluster. MSK Serverless is a
# separate resource type (aws_msk_serverless_cluster) and has different billing
# semantics (per-partition-hour). Provisioned is used here for explicit broker
# control and to demonstrate tiered storage configuration.
resource "aws_msk_cluster" "lesson_kafka" {
  cluster_name           = "${var.lesson_slug}-msk-${var.student}"
  kafka_version          = var.kafka_version # 3.6.0 supports KRaft mode on MSK Serverless; provisioned still uses Zookeeper internally.
  number_of_broker_nodes = 3                 # 3 brokers is the minimum for HA (replication factor 3). Each broker runs in a separate AZ.

  broker_node_group_info {
    # instance_type: kafka.t3.small = $0.054/h × 3 = $0.162/h (~$4/day).
    # kafka.m5.large = $0.210/h × 3 = $0.63/h (~$15/day) for production.
    instance_type = var.msk_instance_type

    # client_subnets: MSK distributes brokers across these subnets (one per
    # AZ). Count must equal number_of_broker_nodes. Using all 3 private subnets
    # so each broker lands in a different AZ for zone-failure resilience.
    client_subnets  = aws_subnet.private[*].id
    security_groups = [aws_security_group.kafka.id]

    # storage_info specifies the local EBS volume per broker. 100 GB covers
    # the lab comfortably. With tiered storage, local SSD acts as a cache for
    # recent data; older segments offload to S3.
    storage_info {
      ebs_storage_info {
        volume_size = 100 # GB per broker. Minimum 1 GB, maximum 16384 GB. Charge: $0.10/GB-month (local tier).
      }
    }
  }

  # client_authentication.sasl.iam = true enables IAM SASL authentication.
  # Clients authenticate using their AWS IAM identity (EC2 instance profile,
  # ECS task role, Lambda execution role) via STS. No password management.
  client_authentication {
    sasl {
      iam = true # IAM SASL — zero-password auth via STS. Clients need aws-msk-iam-auth.jar in classpath.
    }
  }

  # encryption_info defines in-transit and at-rest encryption for the cluster.
  encryption_info {
    # encryption_in_transit.client_broker = "TLS" forces all client ↔ broker
    # connections to use TLS. "TLS_PLAINTEXT" allows both. "PLAINTEXT" disables
    # TLS. Use "TLS" for all production deployments.
    encryption_in_transit {
      client_broker = "TLS" # Enforce TLS for client-to-broker. Clients must use SSL endpoint port 9098.
      in_cluster    = true  # Encrypt broker-to-broker replication traffic within the cluster.
    }
  }

  # storage_mode = "TIERED" enables MSK Tiered Storage. Hot data stays on
  # local SSD (fast, expensive $0.10/GB-month). Cold data (past
  # local.retention.ms) offloads to S3 warm tier ($0.023/GB-month, 4× cheaper).
  # IMPORTANT: tiered storage does NOT support compacted topics
  # (cleanup.policy=compact) — only time-based retention topics can tier.
  storage_mode = "LOCAL"

  # enhanced_monitoring = "PER_BROKER" adds per-broker CloudWatch metrics:
  # BytesInPerSec, BytesOutPerSec, MessagesInPerSec, FetchMessageConversions.
  # "DEFAULT" has basic cluster metrics. "PER_TOPIC_PER_BROKER" is most
  # granular but expensive in CloudWatch put-metric costs.
  enhanced_monitoring = "PER_BROKER"

  # open_monitoring enables the Prometheus JMX exporter on each broker so
  # external Prometheus/Grafana can scrape Kafka JVM and broker metrics.
  # Lab: disabled. Production with Grafana: enable prometheus.jmx_exporter.
  open_monitoring {
    prometheus {
      jmx_exporter {
        enabled_in_broker = false # Disabled — no Prometheus stack in the lab.
      }
      node_exporter {
        enabled_in_broker = false # Disabled — no node-level Prometheus metrics needed.
      }
    }
  }

  # logging_info.broker_logs routes MSK broker logs to CloudWatch Logs and/or
  # S3. Broker logs capture startup errors, ISR changes, and shutdown events.
  # In the AWS provider schema, broker_logs is nested inside logging_info.
  logging_info {
    broker_logs {
      cloudwatch_logs {
        enabled   = true # Stream logs to CloudWatch for debugging broker restarts and ISR changes.
        log_group = aws_cloudwatch_log_group.msk_broker_logs.name
      }
      # s3_logs block omitted. S3 broker log archiving not needed for lab.
    }
  }

  tags = local.common_tags
}

# CloudWatch log group for MSK broker logs. Retained 7 days for the lab.
resource "aws_cloudwatch_log_group" "msk_broker_logs" {
  name              = "/aws/msk/${var.lesson_slug}/broker"
  retention_in_days = 7 # 7 days for lab. Production: 30-90 days for audit compliance.

  tags = local.common_tags
}

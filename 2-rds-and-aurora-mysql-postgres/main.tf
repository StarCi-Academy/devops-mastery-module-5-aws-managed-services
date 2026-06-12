# ---------------------------------------------------------------------------
# Data sources — discover the default VPC and its subnets dynamically
# ---------------------------------------------------------------------------

data "aws_vpc" "default" {
  # Use the default VPC when no explicit vpc_id is provided
  default = var.vpc_id == "" ? true : false

  # Optionally filter by explicit ID when the caller specifies one
  dynamic "filter" {
    for_each = var.vpc_id != "" ? [var.vpc_id] : []
    content {
      name   = "vpc-id"
      values = [filter.value]
    }
  }
}

data "aws_subnets" "private" {
  # Discover subnets belonging to the target VPC
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# ---------------------------------------------------------------------------
# Networking: security group + DB subnet group
# ---------------------------------------------------------------------------

resource "aws_security_group" "db" {
  # Security group allowing Postgres port inbound from within the VPC
  name        = "${local.name_prefix}-db-sg"
  description = "Allow PostgreSQL inbound from VPC CIDR only"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    # Port 5432 — standard Postgres wire protocol
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
    description = "PostgreSQL inbound from VPC CIDR"
  }

  egress {
    # Allow all outbound so AWS internal endpoints (CloudWatch, SSM) remain reachable
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }

  tags = local.common_tags
}

resource "aws_db_subnet_group" "lesson" {
  # Subnet group must span >=2 AZs to enable Multi-AZ on aws_db_instance
  name       = "${local.name_prefix}-subnet-group"
  subnet_ids = data.aws_subnets.private.ids

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# RDS Postgres single-AZ — free-tier db.t4g.micro
# ---------------------------------------------------------------------------

resource "aws_db_instance" "lesson_rds" {
  # Unique identifier scoped per student to avoid name clashes in shared accounts
  identifier = "lesson-rds-${var.student}"

  # engine = "postgres": community Postgres; pin engine_version to avoid
  # auto-upgrade surprises (incompatible extensions, behavior changes)
  engine         = "postgres"
  engine_version = var.rds_engine_version

  # db.t4g.micro: 2 vCPU + 1GB RAM Graviton ARM — only free-tier eligible class
  instance_class = var.rds_instance_class

  # 20GB is the minimum for RDS Postgres; gp3 gives 3000 IOPS baseline free
  # (gp2 only gives 3 IOPS/GB = 60 IOPS for 20GB — far too slow)
  allocated_storage = 20
  storage_type      = "gp3"

  # Database and credentials
  username = "lessonuser"
  password = var.db_password
  db_name  = "lessondb"

  # multi_az = false starts single-AZ for free-tier; students enable it in Flow 2
  # via aws rds modify-db-instance --multi-az --apply-immediately
  multi_az = false

  # publicly_accessible = false is mandatory for security: DB only reachable
  # inside the VPC; a bastion EC2 or VPN provides external access
  publicly_accessible = false

  # skip_final_snapshot = true skips the snapshot at destroy to avoid
  # accumulating $0.095/GB-month after the lab session ends
  # Production: false + final_snapshot_identifier for emergency backup
  skip_final_snapshot = true

  # backup_retention_period = 1 keeps one day of PITR — minimum for the lab
  # Production: 7–35 days depending on RPO SLA
  backup_retention_period = 1

  # deletion_protection = false allows terraform destroy in the lab
  # Production: true to prevent accidental CLI destruction
  deletion_protection = false

  # Network placement: subnet group + security group
  db_subnet_group_name   = aws_db_subnet_group.lesson.name
  vpc_security_group_ids = [aws_security_group.db.id]

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# Aurora PostgreSQL cluster — Serverless v2 (provisioned engine_mode)
# ---------------------------------------------------------------------------

resource "aws_rds_cluster" "lesson_aurora" {
  # cluster_identifier is the DNS-level name of the Aurora cluster
  cluster_identifier = "lesson-aurora-${var.student}"

  # aurora-postgresql: Aurora's Postgres-compatible engine
  # engine_mode = "provisioned" is required for Serverless v2;
  # the legacy serverless v1 used engine_mode = "serverless" (deprecated)
  engine      = "aurora-postgresql"
  engine_mode = "provisioned"

  # Pin to the same Postgres version as the RDS instance for direct comparison
  engine_version = var.aurora_engine_version

  # Database and credentials
  database_name   = "lessondb"
  master_username = "lessonuser"
  master_password = var.db_password

  # skip_final_snapshot = true for lab cleanup; production needs false + identifier
  skip_final_snapshot = true

  # storage_encrypted is immutable-after-create on Aurora — must be enabled now
  # Cannot be changed later without snapshot + restore (causes downtime)
  storage_encrypted = true

  backup_retention_period = 1

  # serverlessv2_scaling_configuration declares ACU range for Serverless v2 instances
  # min_capacity = 0.5 is the hard floor; max_capacity = 4.0 caps burst for lab cost control
  # Production max is 128 ACU
  serverlessv2_scaling_configuration {
    min_capacity = var.aurora_min_capacity
    max_capacity = var.aurora_max_capacity
  }

  # Network placement
  vpc_security_group_ids = [aws_security_group.db.id]
  db_subnet_group_name   = aws_db_subnet_group.lesson.name

  tags = local.common_tags
}

resource "aws_rds_cluster_instance" "lesson_aurora_writer" {
  # Aurora splits resource into cluster (storage + config) and instance (compute)
  # instance_class = "db.serverless" activates Serverless v2 ACU scaling on this compute node
  identifier         = "lesson-aurora-writer-${var.student}"
  cluster_identifier = aws_rds_cluster.lesson_aurora.id
  instance_class     = "db.serverless"

  # Inherit engine and version from the cluster to ensure consistency
  engine         = aws_rds_cluster.lesson_aurora.engine
  engine_version = aws_rds_cluster.lesson_aurora.engine_version

  tags = local.common_tags
}

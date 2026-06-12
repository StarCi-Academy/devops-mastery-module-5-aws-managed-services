locals {
  common_tags = {
    Lesson  = var.lesson_slug
    Student = var.student
    Course  = "devops-mastery"
    Module  = "4-aws-managed-services"
  }
}

# ---------------------------------------------------------------------------
# DynamoDB single-table — one table holds User + Order + OrderItem entities,
# distinguished by overloaded PK/SK prefixes. One GSI serves the
# "orders by status" access pattern the primary key cannot.
# ---------------------------------------------------------------------------
resource "aws_dynamodb_table" "ecommerce" {
  name = "${var.lesson_slug}-${var.student}"

  # PAY_PER_REQUEST = on-demand: no capacity planning, handles bursts, billed
  # per request. PROVISIONED requires read_capacity/write_capacity below.
  billing_mode = var.billing_mode

  # Primary key: PK (partition) decides the physical partition; SK (sort)
  # orders items within a partition and enables begins_with hierarchical reads.
  hash_key  = "PK"
  range_key = "SK"

  # read/write_capacity only apply when billing_mode = PROVISIONED. They are
  # ignored under PAY_PER_REQUEST; set to 0 there to keep the plan clean.
  read_capacity  = var.billing_mode == "PROVISIONED" ? 5 : 0
  write_capacity = var.billing_mode == "PROVISIONED" ? 5 : 0

  # Every attribute used as a table or index key must be declared with its
  # type (S=string, N=number, B=binary). Non-key attributes are schemaless and
  # NOT declared here — DynamoDB is schema-on-write only for keys.
  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }
  attribute {
    name = "GSI1PK"
    type = "S"
  }
  attribute {
    name = "GSI1SK"
    type = "S"
  }

  # GSI1 — an inverse index with its OWN independent partition/sort key, so it
  # serves an access pattern the base key cannot ("all orders in status X,
  # newest first"). A GSI is always eventually consistent.
  global_secondary_index {
    name      = "GSI1"
    hash_key  = "GSI1PK"
    range_key = "GSI1SK"

    # ALL copies every attribute into the index — simplest, but doubles index
    # storage and write cost. KEYS_ONLY projects only keys; INCLUDE projects
    # named non_key_attributes — use those to trim cost in production.
    projection_type = "ALL"

    # GSI capacity is provisioned separately from the base table and is only
    # read under PROVISIONED billing; under on-demand the GSI inherits it.
    read_capacity  = var.billing_mode == "PROVISIONED" ? 5 : 0
    write_capacity = var.billing_mode == "PROVISIONED" ? 5 : 0
  }

  # TTL auto-deletes items whose epoch-timestamp attribute is in the past.
  # Deletion is best-effort within ~48h, not real-time — never rely on it for
  # exact expiry. Free of charge (no write cost for the TTL delete).
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  # Point-in-time recovery keeps continuous backups for 35 days, enabling
  # restore to any second. Bills ~0.20 USD/GB-month and is NOT disabled on
  # table delete — disable it before deleting to stop the charge.
  point_in_time_recovery {
    enabled = false
  }

  # Encrypt at rest. enabled = true with no kms_key_arn uses the AWS-owned
  # DynamoDB key (free); set kms_key_arn to a customer CMK for compliance.
  server_side_encryption {
    enabled = true
  }

  # Streams emit an ordered change log (INSERT/MODIFY/REMOVE) consumable by
  # Lambda for CDC. NEW_AND_OLD_IMAGES carries the item before AND after each
  # change. Off here; the insane challenge turns it on.
  stream_enabled   = false
  stream_view_type = "NEW_AND_OLD_IMAGES"

  # Guards against an accidental `terraform destroy` / console delete. Left off
  # so the lesson cleanup can tear the table down; turn ON in production.
  deletion_protection_enabled = false

  # STANDARD = default hot storage. STANDARD_INFREQUENT_ACCESS cuts storage
  # cost ~60% for rarely-read tables at a higher per-request price.
  table_class = "STANDARD"

  tags = {
    Name = "${var.lesson_slug}-table"
  }
}
# ---------------------------------------------------------------------------
# DAX — DynamoDB Accelerator: an in-VPC write-through cache that drops read
# latency from milliseconds to microseconds for hot, repeatedly-read keys.
# Everything here is gated behind enable_dax because DAX has NO free tier.
# ---------------------------------------------------------------------------

# Resolve the default VPC when no vpc_id is supplied. DAX nodes are ENIs that
# must live inside VPC subnets — DAX is never internet-facing.
data "aws_vpc" "selected" {
  default = var.vpc_id == "" ? true : null
  id      = var.vpc_id == "" ? null : var.vpc_id
}

data "aws_subnets" "in_vpc" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.selected.id]
  }
}

# Security group for the DAX nodes. DAX speaks its own binary protocol on TCP
# 8111 (plaintext) / 9111 (encrypted); clients in the VPC connect to that port.
resource "aws_security_group" "dax" {
  count = var.enable_dax ? 1 : 0

  name_prefix = "${var.lesson_slug}-dax-"
  description = "Allow DAX protocol (8111/9111) from within the VPC"
  vpc_id      = data.aws_vpc.selected.id

  ingress {
    description = "DAX protocol from within the VPC"
    from_port   = 8111
    to_port     = 9111
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.selected.cidr_block]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.lesson_slug}-dax"
  }
}

# Subnet group telling DAX which subnets (AZs) it may place nodes in. A
# multi-node cluster spreads nodes across these subnets for AZ-level HA.
resource "aws_dax_subnet_group" "this" {
  count = var.enable_dax ? 1 : 0

  name        = "${var.lesson_slug}-dax-subnets"
  description = "Subnets the DAX cluster places its nodes in"
  subnet_ids  = data.aws_subnets.in_vpc.ids
}

# IAM role the DAX cluster assumes to read/write the underlying DynamoDB table
# on a cache miss / write-through. Trust policy lets the DAX service assume it.
data "aws_iam_policy_document" "dax_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["dax.amazonaws.com"]
    }
  }
}

# Least-privilege table policy: DAX may only touch THIS table, not every table
# in the account. Scoping to the table ARN is the security crux here.
data "aws_iam_policy_document" "dax_table" {
  statement {
    actions = [
      "dynamodb:GetItem",
      "dynamodb:BatchGetItem",
      "dynamodb:Query",
      "dynamodb:Scan",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:DeleteItem",
      "dynamodb:BatchWriteItem",
    ]
    resources = [
      aws_dynamodb_table.ecommerce.arn,
      "${aws_dynamodb_table.ecommerce.arn}/index/*",
    ]
  }
}

resource "aws_iam_role" "dax" {
  count = var.enable_dax ? 1 : 0

  name               = "${var.lesson_slug}-dax-role"
  assume_role_policy = data.aws_iam_policy_document.dax_assume.json

  inline_policy {
    name   = "dax-table-access"
    policy = data.aws_iam_policy_document.dax_table.json
  }

  tags = {
    Name = "${var.lesson_slug}-dax-role"
  }
}

resource "aws_dax_cluster" "this" {
  count = var.enable_dax ? 1 : 0

  # Names the cluster; the cluster endpoint DNS derives from it.
  cluster_name = "${substr(var.lesson_slug, 0, 20)}-dax"

  # Role DAX assumes to reach DynamoDB on cache miss / write-through.
  iam_role_arn = aws_iam_role.dax[0].arn

  # Node instance type — dax.t3.small is the cheapest. Memory sizes the cache.
  node_type = var.dax_node_type

  # Total node count: 1 = single node (no HA); 3 = primary + 2 replicas for HA.
  replication_factor = var.dax_replication_factor

  # Where nodes live (subnets/AZs) and what may reach them (TCP 8111/9111).
  subnet_group_name  = aws_dax_subnet_group.this[0].name
  security_group_ids = [aws_security_group.dax[0].id]

  # Encrypt the DAX endpoint in transit. TLS = encrypted protocol on 9111;
  # NONE = plaintext on 8111. Encrypt at rest via the server_side_encryption block.
  cluster_endpoint_encryption_type = "TLS"

  server_side_encryption {
    enabled = true
  }

  tags = {
    Name = "${var.lesson_slug}-dax"
  }
}

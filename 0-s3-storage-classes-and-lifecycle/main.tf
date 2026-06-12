# ---------------------------------------------------------------------------
# Locals — naming + common tags. S3 bucket names share ONE global namespace,
# so every name carries a random suffix to stay globally unique.
# ---------------------------------------------------------------------------

locals {
  common_tags = {
    Lesson  = var.lesson_slug
    Student = var.student
    Course  = "devops-mastery"
    Module  = "4-aws-managed-services"
  }

  primary_bucket = "lesson-s3-primary-${var.bucket_suffix}"
  replica_bucket = "lesson-s3-replica-${var.bucket_suffix}"
  locked_bucket  = "lesson-s3-locked-${var.bucket_suffix}"
}

# ---------------------------------------------------------------------------
# Primary bucket — versioned, with a tier-down lifecycle policy.
# In provider v4+ the bucket resource is a thin shell; versioning, lifecycle
# and replication each live in their own resource.
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "primary" {
  bucket = local.primary_bucket

  # Allow `terraform destroy` to delete the bucket even when it still holds
  # objects/versions — convenient for a lab, dangerous in production.
  force_destroy = true

  tags = {
    Name = "${var.lesson_slug}-primary"
  }
}

# Versioning must be Enabled BEFORE replication can be configured, and it is
# what turns a delete into a delete-marker (the object is recoverable).
resource "aws_s3_bucket_versioning" "primary" {
  bucket = aws_s3_bucket.primary.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Lifecycle: auto-transition objects down the storage-class ladder by age and
# expire noncurrent versions so versioning does not grow storage without bound.
resource "aws_s3_bucket_lifecycle_configuration" "primary" {
  bucket = aws_s3_bucket.primary.id

  # Versioning is a hard prerequisite for the noncurrent_* rules below.
  depends_on = [aws_s3_bucket_versioning.primary]

  rule {
    id     = "tier-down-by-age"
    status = "Enabled"

    # Provider v5 requires every rule to carry a filter (or a prefix). An empty
    # filter {} matches all objects; here we scope the rule to the orders/ prefix.
    filter {
      prefix = "orders/"
    }

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    transition {
      days          = 365
      storage_class = "DEEP_ARCHIVE"
    }

    # Keep an overwritten version recoverable for a week, then reclaim it.
    noncurrent_version_expiration {
      noncurrent_days = 7
    }

    # Reclaim storage held by multipart uploads that never finished.
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# Block all public access on the primary bucket. A defensive default: even if a
# bucket policy or ACL later grants public read, these four switches override it.
resource "aws_s3_bucket_public_access_block" "primary" {
  bucket = aws_s3_bucket.primary.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------------------
# Replica bucket + IAM role + replication rule — gated behind a flag because
# CRR bills inter-region data transfer plus storage in the replica region.
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "replica" {
  count    = var.enable_replication ? 1 : 0
  provider = aws.replica

  bucket        = local.replica_bucket
  force_destroy = true

  tags = {
    Name = "${var.lesson_slug}-replica"
  }
}

resource "aws_s3_bucket_versioning" "replica" {
  count    = var.enable_replication ? 1 : 0
  provider = aws.replica

  bucket = aws_s3_bucket.replica[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

# Trust policy lets the S3 service assume this role to perform replication.
data "aws_iam_policy_document" "replication_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
  }
}

# Permission policy: read versions on the source, write replicas on the target.
data "aws_iam_policy_document" "replication_permissions" {
  statement {
    effect = "Allow"
    actions = [
      "s3:GetReplicationConfiguration",
      "s3:ListBucket",
      "s3:GetObjectVersionForReplication",
      "s3:GetObjectVersionAcl",
    ]
    resources = [
      aws_s3_bucket.primary.arn,
      "${aws_s3_bucket.primary.arn}/*",
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:ReplicateObject",
      "s3:ReplicateDelete",
      "s3:ReplicateTags",
    ]
    resources = var.enable_replication ? ["${aws_s3_bucket.replica[0].arn}/*"] : ["*"]
  }
}

resource "aws_iam_role" "replication" {
  count = var.enable_replication ? 1 : 0

  name_prefix        = "s3-crr-"
  assume_role_policy = data.aws_iam_policy_document.replication_assume.json
}

resource "aws_iam_role_policy" "replication" {
  count = var.enable_replication ? 1 : 0

  name_prefix = "crr-inline-"
  role        = aws_iam_role.replication[0].id
  policy      = data.aws_iam_policy_document.replication_permissions.json
}

resource "aws_s3_bucket_replication_configuration" "primary" {
  count = var.enable_replication ? 1 : 0

  # Replication can only be configured once source versioning is active.
  depends_on = [aws_s3_bucket_versioning.primary]

  role   = aws_iam_role.replication[0].arn
  bucket = aws_s3_bucket.primary.id

  rule {
    id       = "replicate-all-to-replica"
    status   = "Enabled"
    priority = 1

    filter {}

    delete_marker_replication {
      status = "Enabled"
    }

    destination {
      bucket        = aws_s3_bucket.replica[0].arn
      storage_class = "STANDARD"
    }
  }
}

# ---------------------------------------------------------------------------
# Object Lock (WORM) bucket — gated behind a flag. object_lock_enabled can
# ONLY be set at create time; you cannot add Object Lock to an existing bucket.
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "locked" {
  count = var.enable_object_lock_demo ? 1 : 0

  bucket              = local.locked_bucket
  object_lock_enabled = true
  force_destroy       = true

  tags = {
    Name = "${var.lesson_slug}-locked"
  }
}

# Object Lock requires versioning on the bucket.
resource "aws_s3_bucket_versioning" "locked" {
  count = var.enable_object_lock_demo ? 1 : 0

  bucket = aws_s3_bucket.locked[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

# COMPLIANCE mode: no one — not even the root account — can delete or shorten
# the retention of an object version before the retention period elapses.
resource "aws_s3_bucket_object_lock_configuration" "locked" {
  count = var.enable_object_lock_demo ? 1 : 0

  depends_on = [aws_s3_bucket_versioning.locked]

  bucket = aws_s3_bucket.locked[0].id

  rule {
    default_retention {
      mode = "COMPLIANCE"
      days = 1
    }
  }
}

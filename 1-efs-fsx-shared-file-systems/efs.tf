# ---------------------------------------------------------------------------
# EFS — Elastic File System: regional NFS, multi-AZ, elastic capacity.
# ---------------------------------------------------------------------------

resource "aws_efs_file_system" "shared" {
  # Idempotency token: re-running apply with the same token returns the same
  # file system instead of creating a duplicate. Max 64 chars.
  creation_token = "${var.lesson_slug}-efs"

  # generalPurpose = lowest per-operation latency, cap ~35k file ops/s.
  # maxIO trades higher latency for higher aggregate IOPS (>7000 clients).
  performance_mode = "generalPurpose"

  # elastic = throughput scales automatically with load, you pay per use.
  # Alternatives: "bursting" (credits accrue with size) and "provisioned"
  # (fixed MiB/s, requires provisioned_throughput_in_mibps).
  throughput_mode = "elastic"

  # Encrypt data at rest with the AWS-managed EFS KMS key. Set kms_key_id to
  # a custom CMK ARN for compliance; kms_key_id requires encrypted = true.
  encrypted = true

  # Move files to the cheaper Infrequent Access tier after 30 days of no
  # access, and bring them back to primary storage on first access. The EFS
  # API rejects a single lifecycle_policy block combining both transitions
  # ("LifecyclePolicy objects specified are malformed") — each transition
  # must be its own block.
  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  lifecycle_policy {
    transition_to_primary_storage_class = "AFTER_1_ACCESS"
  }

  tags = {
    Name = "${var.lesson_slug}-efs"
  }
}

# One mount target per AZ. A mount target is the in-VPC NFS endpoint (an ENI
# with a private IP) that clients in that AZ connect to. Without a mount
# target in an AZ, instances there cannot reach the file system.
resource "aws_efs_mount_target" "this" {
  for_each = toset(local.mount_target_subnets)

  file_system_id  = aws_efs_file_system.shared.id
  subnet_id       = each.value
  security_groups = [aws_security_group.nfs.id]
}

# Access point: an application-specific entry into the file system that pins a
# POSIX identity and a root directory. Two teams can share one file system but
# each see their own /app subtree with their own uid/gid — no cross-access.
resource "aws_efs_access_point" "app" {
  file_system_id = aws_efs_file_system.shared.id

  # Every NFS request through this access point runs as uid/gid 1000,
  # regardless of the caller's OS user — enforces tenant isolation.
  posix_user {
    uid = 1000
    gid = 1000
  }

  # Expose only /app to clients. creation_info makes EFS create the directory
  # with these owner/permissions if it does not exist yet.
  root_directory {
    path = "/app"

    creation_info {
      owner_uid   = 1000
      owner_gid   = 1000
      permissions = "0755"
    }
  }

  tags = {
    Name = "${var.lesson_slug}-efs-ap-app"
  }
}

# ---------------------------------------------------------------------------
# FSx — fully managed third-party file systems. Both are GATED behind a
# variable because neither is free-tier. Enable only for a deliberate run,
# then destroy immediately.
# ---------------------------------------------------------------------------

# FSx for Lustre — parallel file system for HPC / ML training. Hundreds of
# GB/s aggregate throughput, sub-ms latency, scales across many clients.
resource "aws_fsx_lustre_file_system" "hpc" {
  count = var.enable_fsx_lustre ? 1 : 0

  # SCRATCH_2 = cheapest tier, no replication, for short-lived scratch data.
  # PERSISTENT_1/2 add durability and can link to an S3 data repository.
  deployment_type = "SCRATCH_2"

  # Minimum 1200 GiB for SCRATCH_2; capacity then steps in 2400 GiB units.
  storage_capacity = 1200

  # Lustre lives in exactly one subnet (single AZ). HPC clients should run in
  # the same AZ to avoid cross-AZ latency and data-transfer charges.
  subnet_ids         = [local.mount_target_subnets[0]]
  security_group_ids = [aws_security_group.nfs.id]

  # LZ4 transparently compresses on write — cheaper storage, more effective
  # throughput for compressible scientific data. NONE disables it.
  data_compression_type = "LZ4"

  tags = {
    Name = "${var.lesson_slug}-fsx-lustre"
  }
}

# FSx for OpenZFS — NFS-exported ZFS file system. Snapshots, compression, and
# sub-ms latency for general-purpose Linux workloads that outgrow EFS.
resource "aws_fsx_openzfs_file_system" "zfs" {
  count = var.enable_fsx_openzfs ? 1 : 0

  # SINGLE_AZ_1 = one AZ, lowest cost. MULTI_AZ_1 adds a standby file server
  # in a second AZ and requires preferred_subnet_id.
  deployment_type = "SINGLE_AZ_1"

  # 64 GiB minimum for SSD. Throughput is provisioned separately from capacity.
  storage_capacity = 64

  # MB/s baseline throughput. Valid values depend on deployment_type
  # (64-4096 for SINGLE_AZ_1).
  throughput_capacity = 64

  subnet_ids         = [local.mount_target_subnets[0]]
  security_group_ids = [aws_security_group.nfs.id]

  # The root volume is the NFS export clients mount. ZSTD gives a better
  # compression ratio than LZ4; record_size_kib tunes the ZFS block size.
  root_volume_configuration {
    data_compression_type = "ZSTD"
    record_size_kib       = 128
  }

  tags = {
    Name = "${var.lesson_slug}-fsx-openzfs"
  }
}

output "efs_id" {
  description = "EFS file system ID (fs-xxxx)."
  value       = aws_efs_file_system.shared.id
}

output "efs_dns_name" {
  description = "EFS DNS name. Mount with: mount -t nfs4 <dns>:/ /mnt/efs"
  value       = aws_efs_file_system.shared.dns_name
}

output "efs_access_point_id" {
  description = "EFS access point ID (fsap-xxxx). Mount with -o accesspoint=<id>."
  value       = aws_efs_access_point.app.id
}

output "efs_mount_target_azs" {
  description = "AZs that have an EFS mount target — clients in these AZs can mount."
  value       = [for mt in aws_efs_mount_target.this : mt.availability_zone_name]
}

output "fsx_lustre_dns_name" {
  description = "FSx for Lustre DNS name (empty unless enable_fsx_lustre = true)."
  value       = var.enable_fsx_lustre ? aws_fsx_lustre_file_system.hpc[0].dns_name : ""
}

output "fsx_lustre_mount_name" {
  description = "Lustre mount name, required in the mount command for Lustre."
  value       = var.enable_fsx_lustre ? aws_fsx_lustre_file_system.hpc[0].mount_name : ""
}

output "fsx_openzfs_dns_name" {
  description = "FSx for OpenZFS DNS name (empty unless enable_fsx_openzfs = true)."
  value       = var.enable_fsx_openzfs ? aws_fsx_openzfs_file_system.zfs[0].dns_name : ""
}

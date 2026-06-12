output "rds_endpoint" {
  description = "RDS Postgres endpoint hostname — use as -h argument in psql / pgbench."
  value       = aws_db_instance.lesson_rds.address
}

output "rds_instance_id" {
  description = "RDS instance identifier — used in aws rds modify-db-instance and reboot-db-instance."
  value       = aws_db_instance.lesson_rds.id
}

output "aurora_endpoint" {
  description = "Aurora cluster writer endpoint — connects to the current writer instance."
  value       = aws_rds_cluster.lesson_aurora.endpoint
}

output "aurora_reader_endpoint" {
  description = "Aurora cluster reader endpoint — load-balances across all reader instances."
  value       = aws_rds_cluster.lesson_aurora.reader_endpoint
}

output "aurora_cluster_id" {
  description = "Aurora cluster identifier — used in aws rds describe-db-clusters and failover-db-cluster."
  value       = aws_rds_cluster.lesson_aurora.id
}

output "db_password" {
  description = "Master DB password used for both RDS and Aurora; marked sensitive to suppress console output."
  value       = var.db_password
  sensitive   = true
}

output "vpc_id" {
  description = "VPC ID where the DB resources were deployed."
  value       = data.aws_vpc.default.id
}

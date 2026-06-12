output "bastion_public_ip" {
  description = "Public IP of the bastion EC2. Use this for SSH: ssh -i ~/.ssh/<key>.pem ubuntu@<ip>."
  value       = aws_instance.bastion.public_ip
}

output "redis_primary_endpoint" {
  description = "ElastiCache Redis primary endpoint host. Point redis-cli at this host on port 6379. DNS updates automatically on failover — no client reconfiguration needed."
  value       = aws_elasticache_replication_group.lesson_redis.primary_endpoint_address
}

output "redis_reader_endpoint" {
  description = "ElastiCache Redis reader endpoint (load-balanced across replicas). Use for read-heavy workloads to offload the primary."
  value       = aws_elasticache_replication_group.lesson_redis.reader_endpoint_address
}

output "redis_replication_group_id" {
  description = "Replication group ID. Pass to `aws elasticache test-failover --replication-group-id` to trigger a forced failover in Flow 1."
  value       = aws_elasticache_replication_group.lesson_redis.id
}

output "opensearch_endpoint" {
  description = "OpenSearch domain HTTPS endpoint. Use this in curl: curl -X GET https://<endpoint>/products/_search. No trailing slash."
  value       = aws_opensearch_domain.lesson.endpoint
}

output "opensearch_domain_arn" {
  description = "OpenSearch domain ARN. Useful for scoping IAM policies to this specific domain."
  value       = aws_opensearch_domain.lesson.arn
}

output "msk_cluster_arn" {
  description = "MSK cluster ARN. Pass to `aws kafka describe-cluster-v2 --cluster-arn` to check state and `aws kafka reboot-broker` for Flow 5."
  value       = aws_msk_cluster.lesson_kafka.arn
}

output "msk_bootstrap_brokers_sasl_iam" {
  description = "MSK bootstrap brokers string for IAM SASL clients. Pass as --bootstrap-server to kafka-console-producer/consumer. Format: broker1:9098,broker2:9098,broker3:9098."
  value       = aws_msk_cluster.lesson_kafka.bootstrap_brokers_sasl_iam
}

output "msk_zookeeper_connect" {
  description = "MSK Zookeeper connection string for legacy admin tools. kafka-topics.sh uses bootstrap-server in MSK (not Zookeeper) — this is informational only."
  value       = aws_msk_cluster.lesson_kafka.zookeeper_connect_string
}

output "vpc_id" {
  description = "VPC ID for the lesson. Useful for verifying ENI cleanup on OpenSearch domain deletion."
  value       = aws_vpc.lesson.id
}

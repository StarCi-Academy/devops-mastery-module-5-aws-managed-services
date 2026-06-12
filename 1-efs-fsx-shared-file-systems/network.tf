locals {
  common_tags = {
    Lesson  = var.lesson_slug
    Student = var.student
    Course  = "devops-mastery"
    Module  = "4-aws-managed-services"
  }
}

# Resolve the default VPC when no vpc_id is supplied. EFS mount targets and
# FSx ENIs must live inside a VPC subnet — they are not internet-facing.
data "aws_vpc" "selected" {
  default = var.vpc_id == "" ? true : null
  id      = var.vpc_id == "" ? null : var.vpc_id
}

# One subnet per Availability Zone. EFS needs exactly one mount target per AZ;
# putting a mount target in every AZ a workload runs in keeps NFS traffic in-AZ.
data "aws_subnets" "in_vpc" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.selected.id]
  }
}

# Map each subnet to its AZ so we can pick one subnet per AZ for mount targets.
data "aws_subnet" "each" {
  for_each = toset(data.aws_subnets.in_vpc.ids)
  id       = each.value
}

locals {
  # Deduplicate to one subnet per AZ — a second mount target in the same AZ is rejected.
  subnet_by_az = {
    for s in data.aws_subnet.each : s.availability_zone => s.id...
  }
  mount_target_subnets = [for az, ids in local.subnet_by_az : ids[0]]
}

# Security group that allows inbound NFS (TCP 2049) from within the VPC so any
# EC2 instance in the VPC can mount the file system.
resource "aws_security_group" "nfs" {
  name_prefix = "${var.lesson_slug}-nfs-"
  description = "Allow NFS (2049) for EFS/FSx mount from within the VPC"
  vpc_id      = data.aws_vpc.selected.id

  ingress {
    description = "NFS from within the VPC"
    from_port   = 2049
    to_port     = 2049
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
    Name = "${var.lesson_slug}-nfs"
  }
}

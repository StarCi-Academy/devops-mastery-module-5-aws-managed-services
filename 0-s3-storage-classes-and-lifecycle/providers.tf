terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }
}

# Region comes from AWS_DEFAULT_REGION / AWS_REGION or the var below.
# No static credentials in code — the provider reads them from the
# standard chain (env vars, shared config, or an attached IAM role).
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

# Second provider aliased to the replica region. Cross-region replication
# needs the destination bucket created in a different region from the source.
provider "aws" {
  alias  = "replica"
  region = var.replica_region

  default_tags {
    tags = local.common_tags
  }
}

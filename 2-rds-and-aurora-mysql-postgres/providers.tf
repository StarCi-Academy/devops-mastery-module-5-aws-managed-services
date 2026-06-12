terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      # AWS provider v5 — required for modern RDS/Aurora argument set
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  # Deploy all resources into us-east-1 (free-tier region)
  region = var.aws_region
}

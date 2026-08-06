# The emulated EKS cluster, as IaC. Expressing the substrate in Terraform is
# half the point of this lab (PLAN §4). The AWS provider is pointed at the Floci
# endpoint and told to skip the credential/metadata dances that assume real AWS.
#
# The role_arn / subnet_ids / security_group_ids are passed as strings (mirroring
# the verified CLI call). Floci does not enforce that they reference real IAM/VPC
# objects; creating those as first-class resources is a possible enhancement, but
# it would exercise Floci's IAM/EC2 read-backs for no extra teaching value on the
# EKS surface itself.

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }
}

provider "aws" {
  region                      = var.region
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  s3_use_path_style           = true

  endpoints {
    eks = var.floci_endpoint
    iam = var.floci_endpoint
    ec2 = var.floci_endpoint
    sts = var.floci_endpoint
  }
}

resource "aws_eks_cluster" "gz" {
  name     = var.cluster_name
  role_arn = "arn:aws:iam::${var.account_id}:role/eks-role"
  version  = var.k8s_version

  vpc_config {
    subnet_ids         = ["subnet-11111111", "subnet-22222222"]
    security_group_ids = ["sg-11111111"]
  }
}

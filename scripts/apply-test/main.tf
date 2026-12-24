# Used by test-local.sh only. Same modules as dev, minus EKS: moto has no
# add-ons and no cluster security group, so a plain group stands in for it.

terraform {
  required_version = ">= 1.11"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

module "network" {
  source     = "../../modules/network"
  name       = "local"
  cidr       = "10.99.0.0/16"
  azs        = ["us-east-1a", "us-east-1b"]
  nat_per_az = false
}

resource "aws_security_group" "cluster" {
  name   = "local-cluster"
  vpc_id = module.network.vpc_id
}

module "database" {
  source                   = "../../modules/database"
  name                     = "local"
  vpc_id                   = module.network.vpc_id
  subnet_ids               = module.network.database_subnet_ids
  client_security_group_id = aws_security_group.cluster.id
  instance_class           = "db.t4g.micro"
  multi_az                 = false
  backup_days              = 1
  protect                  = false
}

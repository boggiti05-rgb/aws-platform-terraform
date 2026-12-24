# Has to survive losing a zone: three zones, a NAT gateway in each, a node in
# each, and a standby database.

module "network" {
  source     = "../../modules/network"
  name       = "prod"
  cidr       = "10.20.0.0/16"
  azs        = ["us-east-1a", "us-east-1b", "us-east-1c"]
  nat_per_az = true
}

module "eks" {
  source              = "../../modules/eks"
  name                = "prod"
  kubernetes_version  = "1.36"
  subnet_ids          = module.network.private_subnet_ids
  public_access_cidrs = var.api_allowed_cidrs
  admin_role_arns     = var.admin_role_arns
  nodes               = { instance_type = "m7g.large", min = 3, max = 9, disk_gb = 50 }
}

module "database" {
  source                   = "../../modules/database"
  name                     = "prod"
  vpc_id                   = module.network.vpc_id
  subnet_ids               = module.network.database_subnet_ids
  client_security_group_id = module.eks.security_group_id
  instance_class           = "db.m7g.large"
  storage_gb               = 100
  multi_az                 = true
  backup_days              = 14
}

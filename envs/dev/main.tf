# Cheap on purpose: two zones, one NAT gateway, single-AZ database.
# Losing a zone can take dev down, and that is fine.

module "network" {
  source     = "../../modules/network"
  name       = "dev"
  cidr       = "10.10.0.0/16"
  azs        = ["us-east-1a", "us-east-1b"]
  nat_per_az = false
}

module "eks" {
  source              = "../../modules/eks"
  name                = "dev"
  kubernetes_version  = "1.36"
  subnet_ids          = module.network.private_subnet_ids
  public_access_cidrs = var.api_allowed_cidrs
  admin_role_arns     = var.admin_role_arns
  nodes               = { instance_type = "t4g.medium", min = 2, max = 4 }
}

module "database" {
  source                   = "../../modules/database"
  name                     = "dev"
  vpc_id                   = module.network.vpc_id
  subnet_ids               = module.network.database_subnet_ids
  client_security_group_id = module.eks.security_group_id
  instance_class           = "db.t4g.micro"
  multi_az                 = false
  backup_days              = 1
  protect                  = false
}

locals {
  name_prefix = "aws-3tier-prod"
}

module "network" {
  source = "../../modules/network"

  name_prefix              = local.name_prefix
  vpc_cidr                 = "10.1.0.0/16"
  azs                      = ["ap-south-1a", "ap-south-1b"]
  public_subnet_cidrs      = ["10.1.1.0/24", "10.1.2.0/24"]
  private_app_subnet_cidrs = ["10.1.11.0/24", "10.1.12.0/24"]
  private_db_subnet_cidrs  = ["10.1.21.0/24", "10.1.22.0/24"]
  single_nat_gateway       = false
}

module "compute" {
  source = "../../modules/compute"

  name_prefix            = local.name_prefix
  vpc_id                 = module.network.vpc_id
  public_subnet_ids      = module.network.public_subnet_ids
  private_app_subnet_ids = module.network.private_app_subnet_ids
  instance_type          = "t3.small"
  min_size               = 2
  desired_capacity       = 2
  max_size               = 6
}

module "database" {
  source = "../../modules/database"

  name_prefix             = local.name_prefix
  vpc_id                  = module.network.vpc_id
  private_db_subnet_ids   = module.network.private_db_subnet_ids
  app_security_group_id   = module.compute.app_security_group_id
  db_name                 = "appdb"
  db_username             = "dbadmin"
  engine_version          = "18"
  instance_class          = "db.t4g.small"
  allocated_storage       = 50
  multi_az                = true
  backup_retention_period = 14
  deletion_protection     = true
  skip_final_snapshot     = false
}

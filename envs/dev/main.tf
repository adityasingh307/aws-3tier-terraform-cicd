locals {
  name_prefix = "aws-3tier-dev"
}

module "network" {
  source = "../../modules/network"

  name_prefix              = local.name_prefix
  vpc_cidr                 = "10.0.0.0/16"
  azs                      = ["ap-south-1a", "ap-south-1b"]
  public_subnet_cidrs      = ["10.0.1.0/24", "10.0.2.0/24"]
  private_app_subnet_cidrs = ["10.0.11.0/24", "10.0.12.0/24"]
  private_db_subnet_cidrs  = ["10.0.21.0/24", "10.0.22.0/24"]
  single_nat_gateway       = true
}

module "compute" {
  source = "../../modules/compute"

  name_prefix            = local.name_prefix
  vpc_id                 = module.network.vpc_id
  public_subnet_ids      = module.network.public_subnet_ids
  private_app_subnet_ids = module.network.private_app_subnet_ids
  instance_type          = "t3.micro"
  min_size               = 1
  desired_capacity       = 2
  max_size               = 4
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
  instance_class          = "db.t4g.micro"
  allocated_storage       = 20
  multi_az                = false
  backup_retention_period = 7
  deletion_protection     = false
  skip_final_snapshot     = true
}

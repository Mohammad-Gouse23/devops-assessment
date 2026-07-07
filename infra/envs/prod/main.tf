locals {
  tags = {
    Project     = var.project_name
    Environment = var.environment
  }
}

module "network" {
  source = "../../modules/network"

  project_name       = var.project_name
  environment        = var.environment
  availability_zones = var.availability_zones

  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs

  # Prod: one NAT gateway per AZ for HA — an AZ outage shouldn't take
  # down egress for the whole environment.
  single_nat_gateway = false

  container_port = var.container_port_ecs
  db_port        = var.db_port

  tags = local.tags
}

module "ecs" {
  source = "../../modules/ecs"

  project_name = var.project_name
  environment  = var.environment

  vpc_id                 = module.network.vpc_id
  public_subnet_ids      = module.network.public_subnet_ids
  private_subnet_ids     = module.network.private_subnet_ids
  alb_security_group_id  = module.network.alb_security_group_id
  ecs_security_group_id  = module.network.ecs_security_group_id

  container_image = var.container_image
  container_port  = var.container_port_ecs

  task_cpu      = var.ecs_task_cpu
  task_memory   = var.ecs_task_memory
  desired_count = var.ecs_desired_count
  min_capacity  = var.ecs_min_capacity
  max_capacity  = var.ecs_max_capacity

  tags = local.tags
}

module "rds" {
  source = "../../modules/rds"

  project_name = var.project_name
  environment  = var.environment

  private_subnet_ids     = module.network.private_subnet_ids
  vpc_security_group_ids = [module.network.rds_security_group_id]

  engine            = var.db_engine
  instance_class    = var.db_instance_class
  allocated_storage = var.db_allocated_storage

  multi_az                = var.db_multi_az
  backup_retention_period = var.db_backup_retention_period
  # Prod: protect against accidental destroy and always keep a final snapshot.
  deletion_protection = var.db_deletion_protection
  skip_final_snapshot = false

  tags = local.tags
}

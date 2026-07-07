locals {
  name_prefix = "${var.project_name}-${var.environment}"

  engine_map = {
    postgres = "postgres"
    mysql    = "mysql"
  }

  port_map = {
    postgres = 5432
    mysql    = 3306
  }
}

resource "aws_db_subnet_group" "this" {
  name       = "${local.name_prefix}-db-subnet-group"
  subnet_ids = var.private_subnet_ids

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-db-subnet-group"
  })
}

resource "aws_db_instance" "this" {
  identifier     = "${local.name_prefix}-db"
  engine         = local.engine_map[var.engine]
  engine_version = var.engine_version
  instance_class = var.instance_class

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = var.storage_encrypted

  db_name  = var.db_name
  username = var.db_username

  # AWS-managed master password (stored in Secrets Manager) avoids plaintext
  # secrets in state/tfvars. Set manage_master_user_password = false and
  # supply var.db_password via a secure input if you prefer self-managed creds.
  manage_master_user_password = var.manage_master_user_password

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = var.vpc_security_group_ids

  # RDS must be private: no public IP, no public accessibility
  publicly_accessible = false

  multi_az                = var.multi_az
  backup_retention_period  = var.backup_retention_period
  backup_window            = "03:00-04:00"
  maintenance_window       = "mon:04:30-mon:05:30"
  deletion_protection      = var.deletion_protection
  skip_final_snapshot      = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.name_prefix}-db-final-snapshot"
  apply_immediately         = var.environment != "prod"

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-db"
  })
}

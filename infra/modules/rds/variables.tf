variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the DB subnet group (RDS must not be public)"
  type        = list(string)
}

variable "vpc_security_group_ids" {
  description = "Security groups to attach to the RDS instance (should be the RDS SG only, allowing ingress from ECS SG)"
  type        = list(string)
}

variable "engine" {
  description = "postgres or mysql"
  type        = string
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql"], var.engine)
    error_message = "engine must be either 'postgres' or 'mysql'."
  }
}

variable "engine_version" {
  type    = string
  default = "16.4"
}

variable "instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "allocated_storage" {
  type    = number
  default = 20
}

variable "max_allocated_storage" {
  description = "Upper limit for storage autoscaling"
  type        = number
  default     = 100
}

variable "db_name" {
  type    = string
  default = "appdb"
}

variable "db_username" {
  type    = string
  default = "app_admin"
}

variable "manage_master_user_password" {
  description = "Let AWS manage the master password via Secrets Manager instead of a plaintext var"
  type        = bool
  default     = true
}

variable "multi_az" {
  type    = bool
  default = false
}

variable "backup_retention_period" {
  description = "Days to retain automated backups"
  type        = number
  default     = 7
}

variable "deletion_protection" {
  type    = bool
  default = false
}

variable "skip_final_snapshot" {
  description = "Set false in prod so a final snapshot is always taken on destroy"
  type        = bool
  default     = true
}

variable "storage_encrypted" {
  type    = bool
  default = true
}

variable "tags" {
  type    = map(string)
  default = {}
}

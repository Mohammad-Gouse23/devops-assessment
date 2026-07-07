output "alb_dns_name" {
  value = module.ecs.alb_dns_name
}

output "vpc_id" {
  value = module.network.vpc_id
}

output "db_endpoint" {
  value = module.rds.db_endpoint
}

output "db_master_secret_arn" {
  description = "Secrets Manager ARN holding the auto-generated RDS master password"
  value       = module.rds.master_user_secret_arn
}

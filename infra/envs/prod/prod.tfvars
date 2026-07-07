aws_region   = "ap-south-1"
project_name = "hotelbooking"
environment  = "prod"

availability_zones = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]

# --- RDS: larger, HA, protected ---
db_engine                  = "postgres"
db_instance_class          = "db.r6g.large"
db_allocated_storage       = 100
db_backup_retention_period = 30
db_deletion_protection     = true
db_multi_az                = true

# --- ECS: production capacity with headroom to scale ---
ecs_task_cpu      = "1024"
ecs_task_memory   = "2048"
ecs_desired_count = 3
ecs_min_capacity  = 2
ecs_max_capacity  = 10

container_image = "public.ecr.aws/nginx/nginx:latest"

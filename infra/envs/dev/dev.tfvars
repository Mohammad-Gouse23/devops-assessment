aws_region  = "ap-south-1"
project_name = "hotelbooking"
environment  = "dev"

availability_zones = ["ap-south-1a", "ap-south-1b"]

# --- RDS: small, cheap, disposable ---
db_engine                  = "postgres"
db_instance_class          = "db.t4g.micro"
db_allocated_storage       = 20
db_backup_retention_period = 1
db_deletion_protection     = false
db_multi_az                = false

# --- ECS: minimal capacity ---
ecs_task_cpu       = "256"
ecs_task_memory    = "512"
ecs_desired_count  = 1
ecs_min_capacity   = 1
ecs_max_capacity   = 1

container_image = "public.ecr.aws/nginx/nginx:latest"

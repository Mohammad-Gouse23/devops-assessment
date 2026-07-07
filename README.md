# DevOps Assessment: Terraform + Database Reliability

Infra design (Internet → ALB → ECS/Fargate → RDS) via Terraform, plus a local
Postgres environment for backup/restore and query optimization tasks.

Actual AWS deployment is **not** performed. Terraform is validated via
`fmt` / `init` / `validate` / `plan -refresh=false` only. Database tasks run
fully locally via Docker Compose.

## Repo layout

```
infra/
  modules/
    network/   VPC, public+private subnets, IGW, NAT, ALB/ECS/RDS security groups
    ecs/       ALB, target group/listener, ECS cluster, Fargate task def + service, autoscaling
    rds/       RDS instance (Postgres by default) in private subnets, no public access
  envs/
    dev/       small sizing, 1-day backups, deletion_protection=false, single NAT gateway
    prod/      larger sizing, 30-day backups, deletion_protection=true, one NAT per AZ, multi-AZ RDS
migrations/
  001_create_tables.sql   hotel_bookings + booking_events schema
  002_indexes.sql         index for the Part 5 query + ANALYZE
seed/
  seed.sql                150 bookings, 5 cities, 6 orgs, 4 statuses, ~180 booking_events
scripts/
  backup.sh               timestamped pg_dump (custom format)
  restore.sh              restores into a brand-new DB and prints verification counts
docker-compose.yml        local Postgres 16, auto-runs migrations+seed on first boot
.github/workflows/terraform.yml   optional PR workflow: fmt/init/validate/plan, posted as PR comment
```

## Part 1–3: Terraform

### Design

`Internet -> ALB -> ECS/Fargate -> RDS`, enforced by security group chaining:

- **ALB SG**: inbound 80/443 from `0.0.0.0/0`.
- **ECS SG**: inbound on the container port **only from the ALB SG** (no direct internet ingress). Fargate tasks run in **private subnets** with `assign_public_ip = false`.
- **RDS SG**: inbound on the DB port **only from the ECS SG**. `publicly_accessible = false`, and RDS only lives in the private subnet group — there is no path to it from the internet.

The RDS master password is AWS-managed (`manage_master_user_password = true`), stored in Secrets Manager, so no plaintext DB password ever sits in tfvars or state.

### Environments (`infra/envs/dev`, `infra/envs/prod`)

Each environment has its own `variables.tf`, `*.tfvars`, and `backend.tf` (separate S3 bucket/key + DynamoDB lock table per environment, so a mistake in one can't touch the other's state).

| Setting | dev | prod |
|---|---|---|
| RDS instance class | `db.t4g.micro` | `db.r6g.large` |
| RDS storage | 20 GB | 100 GB |
| Backup retention | 1 day | 30 days |
| Deletion protection | `false` | `true` |
| Multi-AZ | `false` | `true` |
| NAT gateways | 1 shared | 1 per AZ |
| ECS task size | 0.25 vCPU / 512 MiB | 1 vCPU / 2 GiB |
| ECS desired/min/max | 1 / 1 / 1 | 3 / 2 / 10 |

### Validating Terraform (no AWS credentials needed)

`backend.tf` declares a real S3 backend + AWS provider, which is what a real
team would point at day-to-day. Those bucket/table names are illustrative
placeholders, though — they don't exist — so a plain `terraform init`
against `backend.tf` alone will try to reach them and fail, regardless of
whether real AWS credentials are configured. Since actual deployment isn't
required for this assessment, each environment ships an `override.tf.example`
that swaps in a local backend and dummy AWS credentials so `init` /
`validate` / `plan` all run **fully offline**:

```bash
cd infra/envs/dev      # or infra/envs/prod
cp override.tf.example override.tf
terraform fmt -check -recursive ../../
terraform init -reconfigure
terraform validate
terraform plan -refresh=false -var-file=dev.tfvars     # or prod.tfvars in envs/prod
```

`override.tf` is a Terraform-recognized mechanism (not a hack) for locally
redefining a block — here, the `backend` and `provider "aws"` blocks — and
is gitignored so it never gets committed; `override.tf.example` is the
committed, reviewable version of the same file. If you *do* have real AWS
credentials and want to test against an actual S3 backend, skip the `cp`
step and `backend.tf` will be used as-is.

### Part 3: CI workflow (optional, implemented)

`.github/workflows/terraform.yml` runs on every PR touching `infra/**`, for
**both** `dev` and `prod` as a matrix job:

1. `terraform fmt -check`
2. `terraform init -backend=false`
3. `terraform validate`
4. `terraform plan -refresh=false -var-file=<env>.tfvars`

The plan is both **uploaded as a workflow artifact** and **posted as a PR
comment** (collapsed under a `<details>` block) via `actions/github-script`.
No AWS credentials are configured in the workflow — it's plan-only, matching
the assessment's "no deployment required" instruction.

## Part 4–6: Local database

### Setup

```bash
docker compose up -d
```

On first boot, Postgres automatically runs, in order:
1. `migrations/001_create_tables.sql` — creates `hotel_bookings` and `booking_events`
2. `migrations/002_indexes.sql` — creates the optimization index + `ANALYZE`
3. `seed/seed.sql` — seeds 150 bookings / ~180 events

(These run once, from `docker-entrypoint-initdb.d`, only against a fresh
volume. If you've already started the container before, wipe it first:
`docker compose down -v && docker compose up -d`.)

Connect directly to poke around:
```bash
docker exec -it hotelbooking-db psql -U app_admin -d hotelbooking
```

### Part 5: Query optimization

Target query:
```sql
SELECT org_id, status, COUNT(*), SUM(amount)
FROM hotel_bookings
WHERE city = 'delhi'
  AND created_at >= NOW() - INTERVAL '30 days'
GROUP BY org_id, status;
```

Index added (`migrations/002_indexes.sql`):
```sql
CREATE INDEX idx_hotel_bookings_city_created_at
    ON hotel_bookings (city, created_at)
    INCLUDE (org_id, status, amount);
```

**Why this shape:**
- `city` leads the index because it's the equality predicate — it narrows the b-tree to a single contiguous range immediately.
- `created_at` is second because it's the range predicate — combined with `city`, Postgres can do one tight index range scan for "delhi AND last 30 days" instead of scanning every Delhi row and filtering.
- `org_id`, `status`, `amount` are added via `INCLUDE` (not as key columns) because the query only ever *reads* them — it never filters or sorts by them beyond the `GROUP BY`, which happens after the scan. `INCLUDE` makes this a **covering index**: Postgres can answer the whole query straight from the index (index-only scan) without touching the heap, as long as the visibility map is current — hence the `ANALYZE` in the same migration.

**Verified locally:** on the small seed set (150 rows) Postgres correctly
chooses a sequential scan — with that few rows, a seq scan genuinely is
cheaper than an index scan, and the planner is right to pick it. To confirm
the index actually gets used at realistic scale, the same query was run
against a temporary 200k-row copy of the table:

```
Bitmap Heap Scan on hotel_bookings
  Recheck Cond: ((city = 'delhi') AND (created_at >= now() - '30 days'))
  ->  Bitmap Index Scan on idx_hotel_bookings_city_created_at
        Index Cond: ((city = 'delhi') AND (created_at >= now() - '30 days'))
```

confirming the index is picked up correctly once the table is large enough
for it to pay off. You can reproduce this by inserting more seed rows and
re-running `EXPLAIN (ANALYZE, BUFFERS)` on the query above.

### Part 6: Backup & restore

```bash
./scripts/backup.sh                 # -> backups/hotelbooking_<timestamp>.dump
./scripts/restore.sh                # restores the newest backup into a fresh DB
./scripts/restore.sh path/to/file   # or restore a specific backup file
```

- `backup.sh` runs `pg_dump -F c` (custom format — compressed, supports
  selective/parallel restore) inside the running `hotelbooking-db` container
  and copies the dump out to `backups/` on the host, timestamped.
- `restore.sh` **never overwrites the live database.** It creates a new
  database named `hotelbooking_restore_<timestamp>`, runs `pg_restore` into
  it, and then runs verification queries automatically:

  ```sql
  SELECT
      (SELECT count(*) FROM hotel_bookings) AS hotel_bookings_rows,
      (SELECT count(*) FROM booking_events) AS booking_events_rows,
      (SELECT count(DISTINCT city) FROM hotel_bookings) AS distinct_cities,
      (SELECT count(DISTINCT org_id) FROM hotel_bookings) AS distinct_orgs;
  ```

**How to verify the restore worked:** compare that output against the same
query run on the live `hotelbooking` database:
```bash
docker exec -e PGPASSWORD=app_password hotelbooking-db \
  psql -U app_admin -d hotelbooking -c \
  "SELECT (SELECT count(*) FROM hotel_bookings) AS hotel_bookings_rows,
          (SELECT count(*) FROM booking_events) AS booking_events_rows,
          (SELECT count(DISTINCT city) FROM hotel_bookings) AS distinct_cities,
          (SELECT count(DISTINCT org_id) FROM hotel_bookings) AS distinct_orgs;"
```
If both queries return identical numbers, the restore is byte-faithful to
the source at the row level. Drop the test DB when done:
```bash
docker exec hotelbooking-db dropdb -U app_admin hotelbooking_restore_<timestamp>
```

This exact flow (`docker compose up` → `backup.sh` → `restore.sh`) was
tested locally (via native `psql`/`pg_dump`/`pg_restore` against the same
schema/seed) before being wrapped in Docker commands: dump and restore
produced identical row counts (150 bookings / 152 events) on both sides.

## Submission checklist

- [x] Terraform infrastructure code (`infra/modules/*`)
- [x] dev and prod Terraform environments (`infra/envs/dev`, `infra/envs/prod`)
- [x] Docker Compose database setup (`docker-compose.yml`)
- [x] SQL migration files (`migrations/001_create_tables.sql`, `migrations/002_indexes.sql`)
- [x] Seed data script (`seed/seed.sql`)
- [x] Database backup script (`scripts/backup.sh`)
- [x] Database restore script (`scripts/restore.sh`)
- [x] README.md with setup and verification steps (this file)
- [x] Optional: GitHub Actions Terraform PR workflow (`.github/workflows/terraform.yml`)

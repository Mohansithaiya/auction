# AWS deployment scripts

CLI-driven provisioning for BidVerse: RDS Postgres + S3 (product images) + ECS Fargate (backend) + S3/CloudFront (frontend).

Run in order from this directory:

```
./01-network.sh          # default VPC lookup + security groups
./02-secrets-rds.sh       # Secrets Manager DB password + RDS Postgres instance
./03-s3-buckets.sh        # product-images (public-read) + frontend (private) buckets
./04-schema-init.sh       # one-time: create tables via Hibernate ddl-auto=update
./05-ecr-build-push.sh    # docker build + push backend image to ECR
./06-ecs-alb.sh           # IAM roles, task definition, ALB, ECS cluster + service
./07-cloudfront.sh        # CloudFront distribution (frontend + backend origins, avoids mixed content)
./08-deploy-frontend.sh   # npm run build + sync to S3 + CloudFront invalidation
```

Each script is idempotent — safe to re-run. Resource IDs are cached in `.env.aws` (gitignored) so later scripts can find what earlier ones created.

To tear everything down: `./teardown.sh` (asks for confirmation, deletes in reverse order, including the RDS data).

## Why CloudFront proxies the backend too

The ALB has no custom domain, so it can't get an ACM certificate and only serves plain HTTP. The frontend is served over HTTPS via CloudFront. A browser blocks "mixed content" (fetch/XHR/WebSocket) from an HTTPS page to an HTTP origin, so `/auth/*`, `/buyer/*`, `/host/*`, `/seller/*`, `/health`, `/ws`, and `/ws-sockjs/*` are configured as CloudFront cache behaviors pointed at the ALB origin. The frontend is built with `VITE_API_BASE_URL=https://<cloudfront-domain>`, so everything — static assets and API/WS calls — goes through the one HTTPS domain.

If you later put a real domain in front of the ALB with an ACM cert, you can simplify back to calling the ALB directly.

## Known simplifications

- AWS CLI is currently authenticated as the **root account**. Fine for standing this up, but rotate to a scoped IAM user before doing ongoing work.
- No custom domain — CloudFront serves on its default `*.cloudfront.net` hostname.
- RDS is `db.t4g.micro`, single-AZ — bump `--db-instance-class`/add `--multi-az` in `02-secrets-rds.sh` if you need more headroom/resilience.

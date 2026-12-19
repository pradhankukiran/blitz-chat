# AWS reference infrastructure

This Terraform configuration is a starting point for running BlitzChat on AWS:

- ECR repository
- App Runner service with VPC connector
- RDS PostgreSQL 16
- ElastiCache Redis
- S3 bucket for uploads

It intentionally uses the default VPC for brevity. For production, move resources into private
subnets, add TLS termination (ALB/CloudFront), and use Secrets Manager/SSM for credentials.

```bash
cd infra/terraform
terraform init
terraform plan \
  -var="db_password=..." \
  -var="phx_host=chat.example.com" \
  -var="metrics_token=..." \
  -var="secret_key_base=..."
terraform apply
```

Build and push the image to ECR before the first apply, or apply with a placeholder and let the
GitHub Actions deploy workflow push the image afterwards.

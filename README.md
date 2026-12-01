# invoiceflow-platform

A self-service platform for running containerized services on AWS, built with OpenTofu (Terraform compatible) and GitHub Actions. The first workload on it is a small invoice processing app.

Status: in progress.

## The problem

Development teams that need a new service usually file a ticket and wait days for the infrastructure team. When services are set up by hand, each one ends up different: one has no alarms, another has no HTTPS, another keeps a database password in an environment variable.

This project gives teams a standard path instead. A team describes its service in one small config file and opens a pull request. The platform turns that into a service running on AWS with HTTPS, autoscaling, logging, alarms, secrets and a deployment pipeline, the same way every time. Changes go to dev automatically and to prod after an approval.

## The workload

Finance uploads CSV files of invoices. The app checks every row, totals amounts per supplier and month, flags unusual amounts, stores the results and produces a downloadable report.

Processing a large file can take a while, so the work is split in two:

1. The API service accepts the request, creates a job and returns a presigned S3 upload URL. It responds immediately.
2. The file goes straight to S3. S3 sends an event to an SQS queue.
3. The worker service reads from the queue, processes the file, saves the results to RDS and writes a report back to S3.
4. Files that fail three times move to a dead-letter queue, and an alarm is sent.

## Targets

These are the goals the project is measured against. Each will be updated with the actual result once it is built and tested.

| Target | Result |
|---|---|
| A new service running in prod in under 15 minutes, by adding one config file | not yet tested |
| A failed deployment rolls back automatically | not yet tested |
| No stored credentials anywhere (OIDC for CI, IAM roles for tasks, Secrets Manager for the database) | not yet tested |
| The worker scales out with the queue and back in when it is empty | not yet tested |
| Every change goes through a pull request with checks and a posted plan | not yet tested |

## Scope

| In scope | Out of scope for now |
|---|---|
| VPC across 2 AZs with NAT and VPC endpoints | Multiple regions |
| ECR, ECS Fargate (API and worker services) | Kubernetes (EKS) |
| ALB with HTTPS (ACM, Route 53) | WAF |
| RDS PostgreSQL, Secrets Manager, KMS | Blue/green deployments |
| S3, SQS with a dead-letter queue | A frontend web UI |
| Autoscaling on CPU (API) and queue depth (worker) | |
| CloudWatch logs, dashboard and alarms with SNS email | |
| GitHub Actions with OIDC: checks, plan on PR, deploy dev, approval, deploy prod | |
| Security scanning (Checkov) in CI | |

## Architecture

Diagram coming in phase 1.

- Users reach an application load balancer in public subnets
- The API and worker run on ECS Fargate in private subnets
- RDS runs in private subnets and is reachable only from the services
- S3 and SQS are reached through VPC endpoints
- Images are built by GitHub Actions and stored in ECR

## Plan

| Phase | Work | Status |
|---|---|---|
| 1 | Foundation: repo, network, ECR, domain and certificate | in progress |
| 2 | Containerize the API and worker, build and push from CI | |
| 3 | The ecs-service module | |
| 4 | Data: RDS, Secrets Manager, S3, SQS | |
| 5 | App CI/CD with approval and rollback | |
| 6 | Operations: dashboard, alarms, runbook, failure test | |
| 7 | Security scanning, cost breakdown, decision records, demo | |

## Decisions

Short records of why things were chosen. Full records will be in `docs/decisions/`.

- ECS Fargate over EKS: no control plane cost and less to operate at this size
- Fargate over ECS on EC2: no servers to patch or scale
- SQS between the API and worker: retries, buffering for spikes, and the API stays fast
- Presigned uploads to S3: files never pass through the API
- One NAT gateway in dev, one per AZ in prod: cost in dev, availability in prod

## Cost

Estimated while running: roughly $0.15 to $0.25 per hour for dev (NAT gateway, ALB, Fargate tasks, RDS). Dev is destroyed at the end of each working session. Prod is only brought up for testing and the final demo. A breakdown will be added in phase 7.

## Related

- [terraform-aws-labs](https://github.com/alialsaleh560/terraform-aws-labs): the labs this project builds on (remote state, modules, CI/CD with OIDC, import and troubleshooting)

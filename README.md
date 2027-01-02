# invoiceflow-platform

A self-service platform for running containerized services on AWS, built with OpenTofu (Terraform compatible) and GitHub Actions. The first workload on it is a small invoice processing app.

Status: phases 1 to 4 are done. The API and the worker run on ECS Fargate in dev behind HTTPS at dev.invoiceflow.alialsaleh-cloud.com, and an uploaded CSV is processed end to end. Phase 5 (CI/CD and prod) is in progress.

## The problem

Development teams that need a new service usually file a ticket and wait days for the infrastructure team. When services are set up by hand, each one ends up different: one has no alarms, another has no HTTPS, another keeps a database password in an environment variable.

This project gives teams a standard path instead. A team describes its service in one small config file and opens a pull request. The platform turns that into a service running on AWS with HTTPS, autoscaling, logging, alarms, secrets and a deployment pipeline, the same way every time. Changes go to dev automatically and to prod after an approval.

## The workload

Finance uploads CSV files of invoices. The app checks every row, totals amounts per supplier, flags unusual amounts, stores the results and produces a downloadable report. Later the app will also accept PDF and photo invoices, using Amazon Textract to read them.

Processing a large file can take a while, so the work is split in two:

1. The API service accepts the request, creates a job and returns a presigned S3 upload URL. It responds immediately.
2. The file goes straight to S3. S3 sends an event to an SQS queue.
3. The worker service reads from the queue, processes the file, saves the results to RDS and writes a report back to S3.
4. Files that fail three times move to a dead-letter queue, and an alarm is sent.

## Targets

These are the goals the project is measured against. Each one gets a result once it has been built and tested.

- A new service running in prod in under 15 minutes, by adding one config file. Not yet tested.
- A failed deployment rolls back automatically. Tested: a wrong database name in dev made the new API tasks crash, ECS rolled back to the previous version, users kept getting 200 responses, and the pipeline stopped before prod.
- No stored credentials anywhere. Done for CI (OIDC), for the tasks (IAM roles) and for the database (the password is managed by RDS in Secrets Manager).
- The worker scales out with the queue and back in when it is empty. Not yet built.
- Every change goes through a pull request with checks and a posted plan. Done. The main branch only accepts pull requests, and the CI checks have to pass before a merge.

## Scope

In scope:

- VPC across 2 AZs with NAT and an S3 gateway endpoint
- ECR, ECS Fargate (API and worker services)
- ALB with HTTPS (ACM, Route 53)
- RDS PostgreSQL, Secrets Manager, KMS
- S3, SQS with a dead-letter queue
- Autoscaling on CPU (API) and queue depth (worker)
- CloudWatch logs, dashboard and alarms with SNS email
- GitHub Actions with OIDC: checks, plan on PR, deploy dev, approval, deploy prod
- Security scanning in CI (Checkov for the infrastructure, ECR scan on push for the images)
- Amazon Textract for PDF and photo invoices (phase 8)

Out of scope for now: multiple regions, Kubernetes (EKS), WAF, blue/green deployments and a frontend web UI.

## Architecture

A diagram will be added. What runs in dev today:

- Route 53: the zone invoiceflow.alialsaleh-cloud.com lives in the project account and is delegated from my main domain with an NS record. dev.invoiceflow.alialsaleh-cloud.com is an alias record pointing at the load balancer.
- An internet-facing ALB in the public subnets. Port 443 uses a free ACM certificate validated through DNS, and port 80 only redirects to HTTPS.
- The API runs as 2 Fargate tasks in the private subnets, one per AZ. Their security group only accepts port 8000 from the ALB's security group.
- The tasks reach ECR and CloudWatch through one NAT gateway. Image layers come from S3, so they go through the free S3 gateway endpoint.
- Images are built by GitHub Actions, tagged with the commit SHA and stored in ECR.

## How the repo is laid out

- bootstrap/github-oidc: the two IAM roles GitHub Actions uses (plan and apply). Applied by hand only.
- infra/shared: things every environment uses. The ECR repositories and the Route 53 zone.
- infra/envs/dev: the dev environment, built only from modules.
- infra/modules: network, alb, ecs-service, database, storage, queue, monitoring and service-access.
- infra/envs/<env>/services.yaml: the list of services in each environment.
- app/<name>: one folder per service with its code and Dockerfile (api, worker, and the hello demo).
- docs: conventions and notes.

## Pipeline

On a pull request: format check, validate for every folder, Checkov, a plan for shared and dev posted as a PR comment, and a test build of both images. None of these get write access to AWS. The plan uses a read-only role, and the image build uses no AWS access at all.

On a merge to main: apply shared, then build and push both images to ECR, then apply dev. The shared jobs need my approval in a GitHub environment. Dev applies automatically.

A separate workflow destroys dev on demand. I run it at the end of every working session.

## Adding a service

A team adds a service by writing one entry in infra/envs/<env>/services.yaml and putting its code and Dockerfile in app/<name>. They don't write any Terraform. For example:

```yaml
hello:
  public: true
  port: 8080
  desired_count: 1
```

From that entry the platform creates the ECR repository invoiceflow-hello, adds the service to the CI build, and runs it on ECS as invoiceflow-dev-hello with its own IAM roles, security group and log group. A public service also gets a target group, a listener rule on the shared load balancer and the DNS name hello.dev.invoiceflow.alialsaleh-cloud.com. The wildcard certificate already covers that name.

Permissions are picked from a short menu (database, s3_sign_uploads, consume_jobs and a few others) listed at the top of services.yaml. Each item maps to one least-privilege policy that the platform owns, so a team never writes IAM or security group rules. Autoscaling works the same way: min_count, max_count, cpu_target, or scale_on: jobs_queue.

I tested this by acting as a new developer and adding the hello service above. From opening the pull request to the service answering over HTTPS took 7 minutes, including my approvals. The plan showed 12 resources to add and nothing to change for the api and worker.

Every service shares the VPC, the cluster, the load balancer, the certificate and the DNS zone, and gets its own tasks, roles, security group and logs. Services are told apart by hostname on port 443, not by port.

To retire a service, remove its entry. The environment deletes the service and everything that belongs to it, but its ECR repository and images are kept as rollback history. A repository only stops being managed once the service is gone from both dev and prod. Bringing a retired service back needs an import block for its repository.

## Plan

- Phase 1, foundation: repo, CI, network, ECR, domain. Done.
- Phase 2, containerize the API and worker, build and push from CI. Done.
- Phase 3, the alb and ecs-service modules, the API running in dev over HTTPS. Done.
- Phase 4, data: RDS, Secrets Manager, S3, SQS, and the worker. Done.
- Phase 5, app CI/CD with approval and rollback, and the prod environment. Done.
- Phase 6, operations: dashboard, alarms, autoscaling, runbook, failure test. Done.
- Phase 7, the services.yaml golden path (done), decision records (done), security fixes, database migrations as their own pipeline step instead of CREATE TABLE at API startup, cost breakdown, demo. In progress.
- Phase 8, read PDF and photo invoices with Amazon Textract (AnalyzeExpense), feeding the same validation and anomaly checks as CSV uploads.

## Decisions

Short notes on why things were chosen. The bigger ones have full records in [docs/decisions](docs/decisions/README.md).

- ECS Fargate over EKS: no control plane cost and less to operate at this size.
- Fargate over ECS on EC2: no servers to patch or scale.
- SQS between the API and the worker: retries, buffering for spikes, and the API stays fast.
- Presigned uploads to S3: files never pass through the API.
- One NAT gateway in dev, one per AZ in prod: cost in dev, availability in prod.
- An S3 gateway endpoint but no interface endpoints. The gateway endpoint is free. Interface endpoints are charged per service and per AZ, and at this traffic they would cost more than the NAT data they save. They also wouldn't remove the NAT, because other traffic still needs it.
- A delegated subdomain instead of records in my main account. CI only has access to the project account, and a mistake can only affect invoiceflow names.
- Images tagged with the commit SHA in immutable repositories. I always know which commit is running, and rolling back means picking an older tag.
- TLS ends at the ALB. Traffic to the tasks stays in private subnets and is limited by security groups.
- The pipeline sets the image tag from the commit SHA. Dev and prod deploy the images built in the same run, and prod only gets a commit that is already running in dev.
- Python dependencies are fully pinned. requirements.in holds the ranges I want, and requirements.txt pins every package, including the indirect ones.
- The AWS account is on the Free plan, which allows at most 1 day of RDS backups. Prod is Multi-AZ with 1-day backups; on a paid account it would keep 7 days.

## Problems I ran into

- The validate job failed on a folder that didn't exist. The bootstrap had never been committed, and my branch was made from an old main. I committed it on its own branch, merged it and pulled main into my branch.
- The first plan job failed with "Credentials could not be loaded". The repository variables holding the role ARNs had never been set.
- infra/shared installed AWS provider 6.x instead of 5.x because its providers.tf was empty. I filled it in, deleted the lock file and the .terraform folder, and ran init again.
- A job that uses a GitHub environment that doesn't exist yet makes GitHub create it with no protection. I created the shared environment myself first, limited to main.
- ECR said my repositories didn't exist. My CLI's default region was us-east-1 and everything is in eu-central-1.
- Each image push left two extra untagged entries in ECR, and scan on push found nothing to scan. Newer Docker versions push an image index with a provenance attestation. The tag sat on the index, so the scan couldn't find the image, and my "delete untagged images after 7 days" rule could have deleted the real layers. Building with --provenance=false fixed both.
- docker login to ECR returned 400 Bad Request. Windows PowerShell 5.1 changes text piped into another program. Running the same pipe through cmd worked.
- The API returned 503 in dev because every task failed its health check with a 500. The logs showed an error inside FastAPI's code, not mine. I pulled the exact image from ECR, got the same 500 on my laptop, and compared pip freeze between my local image and the ECR image. One package differed: opentelemetry-api, an indirect dependency of FastAPI, which had a breaking release between my local build and the CI build. My local build cache had kept the old version. I pinned the whole dependency tree from the image that worked and deployed the new image.
- The pull request for a brand-new service would have failed to plan. I caught it with tofu console before opening the PR. Dev looked up each service's ECR repository with a data source, and the new repository only gets created when infra/shared is applied after the merge. The repository address follows a fixed pattern, so I now build it from the account, the region and the service name instead of looking it up.
- Removing a service from dev's services.yaml would have deleted its ECR repository and every image in it, even if prod was still running that service, because shared built the repository list from dev only and had force_delete on. Shared and CI now read both files, and the repositories are set to be forgotten instead of deleted.

## Cost

Dev costs about $2 a day while it's up: roughly $1 for the NAT gateway, $0.55 for the ALB and $0.60 for two small Fargate tasks. RDS will add to that in phase 4. Dev is destroyed at the end of each working session. What stays up between sessions is the Route 53 zone ($0.50 a month) and a few images in ECR. Prod will only be brought up for testing and the final demo. A full breakdown will be added in phase 7.

## Related

- [terraform-aws-labs](https://github.com/alialsaleh560/terraform-aws-labs): the labs this project builds on (remote state, modules, CI/CD with OIDC, import and troubleshooting)
- [docs/docker-notes.md](docs/docker-notes.md): my notes on Docker from this project

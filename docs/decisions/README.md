# Decision records

Short write-ups of the bigger choices in this project: what the options were, what I picked, and what I gave up. Each one is a separate numbered file. If a decision changes later, I add a new record that replaces the old one instead of rewriting history.

- [0001 Run the API on ECS Fargate behind an ALB, not API Gateway and Lambda](0001-api-on-ecs-fargate.md)
- [0002 Run containers on ECS Fargate, not EKS or ECS on EC2](0002-ecs-fargate-not-eks-or-ec2.md)
- [0003 Process uploads asynchronously: presigned S3 uploads, S3 events, SQS and a separate worker](0003-async-processing-with-s3-and-sqs.md)
- [0004 Keep Terraform state in S3, one state file per layer and environment](0004-remote-state-per-project.md)
- [0005 Let GitHub Actions reach AWS with OIDC, through separate plan and apply roles](0005-github-oidc-and-separate-roles.md)
- [0006 Give the project account its own delegated subdomain](0006-delegated-subdomain.md)
- [0007 One NAT gateway in dev, one per AZ in prod, and only the free S3 endpoint](0007-nat-gateways-and-endpoints.md)
- [0008 Tag images with the commit SHA, build them once and promote them](0008-immutable-sha-images-build-once.md)
- [0009 Pin every Python dependency, including indirect ones](0009-pinned-python-dependencies.md)
- [0010 End TLS at the load balancer](0010-tls-at-the-alb.md)
- [0011 Protect prod with one switch, and tear it down only through a two-lock workflow](0011-prod-protection-and-teardown.md)
- [0012 Live within the AWS Free plan's limits](0012-aws-free-plan-limits.md)
- [0013 Alert on symptoms, through one shared alerts topic](0013-symptom-alarms-and-shared-alerts.md)
- [0014 Destroy dev at the end of every working session](0014-destroy-dev-every-session.md)
- [0015 Retry failed jobs through SQS, park them in a dead-letter queue, and make processing idempotent](0015-retries-dlq-and-idempotency.md)
- [0016 Store jobs in PostgreSQL on RDS, not DynamoDB](0016-postgresql-not-dynamodb.md)
- [0017 Tag each image with the last commit that changed its service](0017-tag-images-by-last-change.md)
- [0018 Cap every app role with a permissions boundary, and limit the deploy role to the project's services](0018-permissions-boundary-and-deploy-allow-list.md)

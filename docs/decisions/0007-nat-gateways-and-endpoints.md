# 0007 One NAT gateway in dev, one per AZ in prod, and only the free S3 endpoint

Status: accepted, December 2026

## Context

The tasks run in private subnets and need outbound access to ECR, CloudWatch, SQS and Secrets Manager. That traffic goes through a NAT gateway, or through VPC endpoints.

## Decision

- Dev has one NAT gateway, shared by both AZs.
- Prod has one NAT gateway per AZ.
- Both have an S3 gateway endpoint. There are no interface endpoints.

## Why

- One NAT gateway costs about $1 a day. In dev, losing internet access if that AZ fails is acceptable. In prod, each AZ keeps working on its own if the other fails, and that resilience is worth the extra cost.
- The S3 gateway endpoint is free, and image layers are pulled from S3, so the biggest downloads skip the NAT entirely.
- Interface endpoints are charged per service and per AZ. Five services in two AZs cost more per hour than a NAT gateway, and they would not remove the NAT, because other traffic still needs it. At this project's traffic, the NAT data they would save is far below the break-even point, which I worked out at roughly a terabyte a month.

## When I would change this

With much more traffic to AWS services, or a rule that traffic must never leave the AWS network, interface endpoints would make sense.

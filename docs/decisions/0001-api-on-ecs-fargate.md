# 0001 Run the API on ECS Fargate behind an ALB, not API Gateway and Lambda

Status: accepted, December 2026

## Context

The API does three small things: it creates a job in PostgreSQL and returns a presigned S3 upload URL, it returns a job's status, and it answers a health check. Files never pass through it, because customers upload straight to S3. Every request takes milliseconds.

There were two realistic ways to run it on AWS.

The first is API Gateway with Lambda functions. API Gateway receives the HTTPS requests and calls a Lambda function per request. There are no servers or containers to run.

The second, which I chose, is a container on ECS Fargate behind an Application Load Balancer. The same image I run on my laptop runs in AWS, always on, with at least two tasks.

## What API Gateway and Lambda would have given me

- I would only pay per request. An HTTP API costs about $1 per million requests, and Lambda is billed per request and per millisecond. When nobody uses the app, it costs nearly nothing. My setup pays for the load balancer and two tasks around the clock, about $1.15 a day in dev, even when it is idle.
- It scales from zero to a lot of traffic by itself, with no scaling rules to write.
- Throttling, API keys, usage plans and JWT authorizers come built in. With an ALB, I would have to add those myself or put something in front of it.

## What it would have cost me

- Limits. An HTTP API integration times out after 30 seconds, and a request can be at most 10 MB. Neither matters for this API today, because uploads go to S3, but they rule out some future features.
- Database connections. Every Lambda instance opens its own connection to PostgreSQL. A traffic spike can open hundreds at once and exhaust the database. The usual fix is RDS Proxy, which adds cost and one more moving part. A container keeps a few steady connections.
- Cold starts. A Lambda function that hasn't run for a while takes longer to answer its first request.
- Two ways of running things. The worker is a long-running process that polls SQS, so it would stay a container. The API as Lambda would mean a second packaging, deployment and debugging model.
- It works differently from my laptop. A container behaves the same locally, in CI's smoke test and in AWS.

## Why I chose ECS Fargate

The point of this project is a standard path for running containerized services. One model for every service, the same image from the smoke test to prod, rolling deployments with automatic rollback, and the same ecs-service module for the API and the worker. Steady database connections and no request time limit were the other reasons.

To be honest about the trade-off: for an API this small with little traffic, API Gateway and Lambda would be cheaper. If the platform had to serve a few requests a day, that would be the better choice.

## When I would change this

- Traffic is low and spiky, and the always-on cost starts to matter more than the uniformity.
- Clients need API keys, per-client rate limits or usage plans. Then I would put API Gateway in front of the existing service, using an HTTP API with a VPC link to the load balancer, and keep the containers.
- A new service is purely event-driven and short, for example a small function that reacts to an S3 upload. That one could be a Lambda function without changing the rest.

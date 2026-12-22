# 0002 Run containers on ECS Fargate, not EKS or ECS on EC2

Status: accepted, December 2026

## Context

The platform runs containerized services: today an API and a worker, later more. I needed a place to run containers on AWS.

## Options

- EKS (Kubernetes). The industry standard for large container platforms, with a huge ecosystem. But the control plane costs money every hour whether anything runs or not, and Kubernetes itself is a lot to operate: upgrades, add-ons, node groups, its own networking and permissions model.
- ECS on EC2. ECS schedules the containers, but I run the EC2 instances underneath. Cheaper at large, steady scale, but I would have to patch, scale and replace servers.
- ECS on Fargate. ECS schedules the containers and AWS runs the servers. I only say how much CPU and memory a task needs.

## Decision

ECS on Fargate. There is no control plane cost and no servers to patch or scale. Each task gets its own network interface and security group, which fits the "only the ALB may reach the API" rule. The ecs-service module stays small: a task definition, a service, two roles and a security group.

## Trade-offs

- Fargate costs more per vCPU than EC2 at steady, high load.
- ECS is AWS-only. Moving to another cloud would mean rewriting the deployment layer, though the images themselves would move as they are.
- Some Kubernetes skills and tools (Helm, operators) don't apply.

## When I would change this

When many teams run dozens of services and need Kubernetes features, or when steady load makes EC2 capacity clearly cheaper.

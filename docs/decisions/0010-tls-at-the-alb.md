# 0010 End TLS at the load balancer

Status: accepted, December 2026

## Decision

HTTPS ends at the ALB, using a free ACM certificate validated through DNS and renewed automatically. Port 80 only redirects to HTTPS. Traffic from the ALB to the tasks is plain HTTP inside the private subnets, and the tasks' security group only accepts it from the ALB's security group.

## Why

It is the standard setup: certificates are managed in one place, the containers stay simple, and the network path inside the VPC is locked down by security groups.

## When I would change this

Rules like PCI DSS, or a zero-trust policy, can require encryption all the way to the application. Then the tasks would get their own certificates and the ALB would forward over HTTPS.

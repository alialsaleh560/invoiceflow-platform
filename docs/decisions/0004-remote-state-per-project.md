# 0004 Keep Terraform state in S3, one state file per layer and environment

Status: accepted, December 2026

## Context

OpenTofu keeps a state file that maps the code to real resources. It has to be shared between my laptop and CI, protected from two runs at once, and recoverable if it gets damaged.

## Decision

- All state lives in one S3 bucket with versioning, encryption and public access blocked.
- Locking uses S3 native lock files (use_lockfile), so no DynamoDB table is needed.
- Every layer has its own state key: the bootstrap roles, shared (ECR and DNS), dev and prod.

## Why

- Small states mean a small blast radius. A mistake in dev can't touch prod's resources, and destroying dev every evening never risks the shared registry or the DNS zone.
- Versioning means a broken state can be restored from an earlier version. I had to do that once during the labs.
- Locking stops CI and my laptop from changing the same environment at the same time.

## Trade-offs

- Values have to cross layers, for example dev needs the zone from shared. I read them with data sources instead of reading another layer's state.
- A copied environment folder with the old backend key would load the wrong state. I learned that the hard way in the labs, when a copied folder planned 17 destroys. Every new environment now gets its key changed first, and I check that the plan shows no destroys.

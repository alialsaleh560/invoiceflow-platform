# 0011 Protect prod with one switch, and tear it down only through a two-lock workflow

Status: accepted, December 2026

## Context

Prod should be protected like a real production system. But it costs about $5 to $6 a day, so I only bring it up for tests and demos, and I need to remove it afterwards.

## Decision

- One variable, allow_destroy, defaults to false. It drives deletion protection and the final snapshot on the database, and force_destroy on the bucket. Normal deployments never set it.
- A separate destroy-prod workflow is the only way to tear prod down. It runs only when started by hand, needs the words "destroy prod" typed in, and waits for approval in the prod environment.
- The workflow first runs a targeted apply that switches the protections off on just the database and the bucket, then destroys everything. Destroy alone can't change settings, so it would be refused.
- If the workflow can't read the state, it fails instead of reporting that there is nothing to destroy.

## Why

The protections stay on all the time, and they can only be lifted on purpose, by a person, through two locks.

## Trade-offs

- Tearing down prod takes longer, about 15 to 20 minutes, because Multi-AZ RDS is slow to change and delete.
- No final snapshot is kept when prod is torn down. For a demo environment that is fine. Real production data would need one.
- My first version checked for an empty state in a way that would also treat a failed state read as "empty", skip the teardown and report success. A safety check has to fail loudly when it can't check.

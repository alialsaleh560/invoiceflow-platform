# 0014 Destroy dev at the end of every working session

Status: accepted, December 2026

## Context

Dev costs about $2.50 a day while it is up, mostly the NAT gateway, the load balancer, the tasks and the database, even when nobody is using it.

## Decision

A destroy-dev workflow, started by hand with a typed confirmation, removes dev at the end of every session. The next merge to main builds it again from scratch. Shared resources (the image registry, the DNS zone, the alerts topic) stay up, because they cost almost nothing and are slow or awkward to recreate.

## Why

Besides the cost, it proves every day that the whole environment can be rebuilt from code alone. Nothing in dev is set up by hand.

## Trade-offs

- A fresh dev takes about 15 minutes to come up, mostly the database.
- A brand-new load balancer means brand-new DNS answers, and some resolvers remember the old ones for a while. My first verification step hung on that, so health checks in the pipeline now have timeouts and retries.
- Anything tied to dev's lifetime starts over each time. That is why the alerts topic moved to shared (see 0013).

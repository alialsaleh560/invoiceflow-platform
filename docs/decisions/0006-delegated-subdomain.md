# 0006 Give the project account its own delegated subdomain

Status: accepted, December 2026

## Context

The app needs DNS names and HTTPS certificates. My domain, alialsaleh-cloud.com, lives in my main AWS account, while the project runs in a separate account.

## Decision

The project account has its own hosted zone, invoiceflow.alialsaleh-cloud.com, created in infra/shared. In the main account's zone, one NS record delegates that name to the project zone's four name servers. Everything under it, such as dev. and prod. and the certificate validation records, is managed by Terraform in the project account.

## Why

- CI only ever needs access to the project account. It never touches the main account, its domain, or anything else hosted there.
- A mistake can only affect invoiceflow names.
- The same pattern scales: another account could get its own delegated subdomain later.

## Trade-offs

- The NS record in the main account was set by hand, once.
- If the project zone were ever deleted and recreated, it would get new name servers, and every invoiceflow name would stop resolving until I updated the NS record. That is why the zone lives in shared, which is never destroyed with dev.

# Conventions

How things are named and tagged in this project, so everything stays consistent.

## Region

Everything runs in eu-central-1 (Frankfurt).

## Names

Pattern: `invoiceflow-<env>-<component>`

| Thing | dev | prod |
|---|---|---|
| VPC | invoiceflow-dev-vpc | invoiceflow-prod-vpc |
| ECS cluster | invoiceflow-dev | invoiceflow-prod |
| API service | invoiceflow-dev-api | invoiceflow-prod-api |
| Worker service | invoiceflow-dev-worker | invoiceflow-prod-worker |
| Queue | invoiceflow-dev-jobs | invoiceflow-prod-jobs |
| Dead-letter queue | invoiceflow-dev-jobs-dlq | invoiceflow-prod-jobs-dlq |
| Bucket | invoiceflow-dev-files-ACCOUNTID | invoiceflow-prod-files-ACCOUNTID |

Buckets get the account ID at the end because bucket names have to be unique across all of AWS, not just my account.

## Tags

Every resource gets these tags. They're set once with `default_tags` in the provider block, so nothing gets missed.

| Tag | Value |
|---|---|
| Project | invoiceflow |
| Environment | dev or prod |
| ManagedBy | opentofu |
| Owner | ali |
| CostCenter | platform |

Anything in the account without `ManagedBy = opentofu` was made by hand.

## Networks

| | dev | prod |
|---|---|---|
| VPC range | 10.30.0.0/16 | 10.40.0.0/16 |
| Availability zones | 2 | 2 |
| NAT gateways | 1, to save money | 1 per AZ, so one AZ going down doesn't cut off the other |

My labs already use 10.10.0.0/16 and 10.20.0.0/16. Keeping every range different means any of these networks could be connected later (peering, VPN) without changing anything.

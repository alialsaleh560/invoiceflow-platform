# 0012 Live within the AWS Free plan's limits

Status: accepted, December 2026

## Context

The project account is on AWS's newer Free plan. Creating prod's database failed with FreeTierRestrictionError, because the plan does not allow RDS backups to be kept longer than one day.

## Decision

Prod keeps 1 day of automated backups instead of 7. It stays Multi-AZ, which the Free plan does allow.

## Trade-offs

- One day of backups is too little for real production. On a paid account this goes back to 7 days, a one-line change in infra/envs/prod/main.tf.
- The Free plan is also limited in time. I keep an eye on when it ends, because the account closes unless it moves to the paid plan.

## What I learned

I merged the fix but re-ran the old failed job, and it failed again. A re-run uses the original commit. The fix needed a new run, from the new merge.

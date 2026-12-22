# 0013 Alert on symptoms, through one shared alerts topic

Status: accepted, December 2026. The move of the topic to shared is in progress.

## Decision

Each environment has five alarms, all about things a customer would notice:

- a message in the dead-letter queue, meaning a job failed for good
- the oldest job waiting more than 10 minutes, meaning the worker is down or stuck
- more than 5 errors from the API in 5 minutes
- more than 5 errors from the load balancer itself in 5 minutes, usually no healthy targets
- an API task failing health checks for 3 minutes

All alarms send to one SNS topic in infra/shared, which emails me when an alarm fires and again when it recovers. The email address is kept in a GitHub secret and marked sensitive, so it never appears in plans or logs.

## Why

- Alarms about symptoms point to real problems. Alarms on every metric lead to alert fatigue, and that is how real outages get missed.
- No data counts as OK. A quiet, empty queue is the healthy state.
- The health check alarm waits 3 minutes, so a normal rolling deploy doesn't trigger it.
- The topic first lived in each environment, so it was deleted with dev every evening, and every new dev meant a new confirmation email. In shared it is created and confirmed once.

## Trade-offs

- Dev and prod alerts go to the same inbox. The alarm names say which environment they come from.
- Moving the topic took two pull requests: first create it in shared, then point the environments at it. Doing both at once would have broken the pull request's plan, because the topic wouldn't exist yet.

# 0015 Retry failed jobs through SQS, park them in a dead-letter queue, and make processing idempotent

Status: accepted, December 2026

## Decision

- When the worker receives a message, SQS hides it for 120 seconds, more than the longest expected processing time.
- The worker deletes the message only after the job succeeds. If it fails or crashes, the message reappears and is retried.
- After 3 receives, SQS moves the message to a dead-letter queue, which keeps it for 14 days so a person can fix the cause and send it back.
- On the third failure, the worker marks the job FAILED, so the customer sees an error instead of waiting forever.
- The worker checks the job's status first and skips jobs that are already DONE, because SQS can deliver a message more than once.

## Trade-offs

- A file that can never succeed, such as one with missing columns, is still retried three times. In my test that took about 4 minutes before the job showed FAILED. The planned fix is to fail validation errors at once and keep retries for temporary errors only.
- If the worker container is killed outright, for example out of memory, it can't mark the job FAILED. The job stays PROCESSING until the message reaches the dead-letter queue, which is why the dead-letter queue has an alarm.

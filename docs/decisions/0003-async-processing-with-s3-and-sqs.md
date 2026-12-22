# 0003 Process uploads asynchronously: presigned S3 uploads, S3 events, SQS and a separate worker

Status: accepted, December 2026

## Context

Customers upload invoice files that can be large and take a while to check. If the API received the file and processed it during the request, the customer would wait on an open connection, large files would hit request limits, and a slow file would tie up the API for everyone.

## Decision

The work is split in two.

1. The API creates a job in PostgreSQL and returns a presigned S3 URL. It answers in milliseconds.
2. The customer uploads the file straight to S3 with that URL. The file never passes through the API.
3. S3 sends an event for new CSV files in uploads/ to an SQS queue.
4. A separate worker service reads the queue, processes the file, writes the report to S3 and marks the job DONE.

## Why

- The API stays small and fast, and can be scaled separately from the heavy work.
- The queue absorbs spikes. A thousand uploads at once just wait in SQS until a worker is free.
- If the worker is down, nothing is lost. Messages wait in the queue for up to 4 days. I saw this happen: an upload sat in the queue for over an hour before the worker existed, and was processed the moment it started.
- Presigned URLs give the customer temporary permission for exactly one file, with no AWS credentials of their own.

## Trade-offs

- More moving parts: a bucket, two queues, an event notification, a queue policy and a second service.
- The customer has to check back for the result instead of getting it in the response.
- SQS delivers at least once, so the worker must be idempotent (see 0015).
- A presigned URL works for anyone who has it until it expires, so it is treated like a short-lived password.

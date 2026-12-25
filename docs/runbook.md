# Runbook

What to do when an alarm email arrives. Every alarm name starts with the environment, for example invoiceflow-dev-... or invoiceflow-prod-..., so first check which one it is. In the commands below, replace dev with prod when needed.

Each section starts with what the alarm means and how urgent it is. Urgent means customers are affected right now or data is at risk. Everything else can wait for working hours.

Before anything else, open the dashboard: CloudWatch, Dashboards, invoiceflow-dev (or invoiceflow-prod). The top row shows what customers feel, the bottom rows show the likely cause.

## dlq-not-empty: a job failed for good

What it means: a job failed three times in a row and its message is now in the dead-letter queue. The customer sees FAILED, or the job is stuck in PROCESSING. Files with missing columns or files that aren't text no longer end up here. They fail straight away with a clear message to the customer. So a message here means something on our side went wrong.

Urgency: one message can wait until morning. Several in a short time, or a steadily growing count, is urgent: something is broken for everyone.

Steps, always in this order:

1. Look at the message to see which file failed.

```
$dlq = aws sqs get-queue-url --queue-name invoiceflow-dev-jobs-dlq --query QueueUrl --output text
aws sqs receive-message --queue-url $dlq --visibility-timeout 0 --query "Messages[].Body" --output text
```

The key looks like uploads/<job id>.csv. The visibility timeout of 0 means you only look at it, and it stays in the queue.

2. Read the worker's logs around that time and find the error.

```
aws logs tail /ecs/invoiceflow-dev-worker --since 2h | Select-String -Pattern "<job id>|ERROR|Traceback" -Context 0,5
```

3. Check what the customer sees.

```
Invoke-RestMethod -Uri "https://dev.invoiceflow.alialsaleh-cloud.com/jobs/<job id>"
```

Then decide what kind of problem it is.

- A bug in our code (for example a KeyError on an unusual file): fix it, deploy it, then send the messages back (see below).
- An outage, such as the database or S3 being unavailable: check the dashboard. Once it has recovered, send the messages back.
- Something new: keep the message in the queue. It stays there for 14 days.

Sending messages back to the main queue (a redrive), only after the fix is deployed:

```
$dlqArn = aws sqs get-queue-attributes --queue-url $dlq --attribute-names QueueArn --query Attributes.QueueArn --output text
aws sqs start-message-move-task --source-arn $dlqArn
```

Without a fix, the messages fail three more times and come straight back. If the customer has already uploaded the file again, check the job first, so it isn't processed twice.

## jobs-waiting-too-long: the oldest job has waited over 10 minutes

What it means: nobody is processing the queue. The worker is down, stuck or crashing.

Urgency: urgent. Every new upload is waiting.

1. Is the worker running?

```
aws ecs describe-services --cluster invoiceflow-dev --services invoiceflow-dev-worker --query "services[0].[desiredCount,runningCount,events[0:5]]"
```

2. If tasks keep stopping, find out why.

```
$task = aws ecs list-tasks --cluster invoiceflow-dev --service-name invoiceflow-dev-worker --desired-status STOPPED --query "taskArns[0]" --output text
aws ecs describe-tasks --cluster invoiceflow-dev --tasks $task --query "tasks[0].[stoppedReason,containers[0].exitCode]"
```

Exit code 137 means it ran out of memory, so give it more memory or find the file that caused it. Exit code 1 means it crashed, so read the logs. CannotPullContainerError means the image tag doesn't exist in ECR.

3. If the worker is running but nothing moves, read its logs. A database it can't reach shows up as connection errors.

## api-5xx: the API returned more than 5 errors in 5 minutes

What it means: requests reached our app, and the app answered with a server error.

Urgency: urgent if it keeps going. Customers are getting errors.

1. Read the API logs for the errors.

```
aws logs tail /ecs/invoiceflow-dev-api --since 30m | Select-String -Pattern "ERROR|Traceback|500" -Context 0,5
```

2. Did it start with a deployment? Check the latest deployment and its image.

```
aws ecs describe-services --cluster invoiceflow-dev --services invoiceflow-dev-api --query "services[0].deployments[].[status,rolloutState,taskDefinition,createdAt]" --output table
```

If a new version caused it, roll back by deploying the previous commit's image. If the circuit breaker already rolled back, the deployment shows as failed.

3. If the logs show database errors, check the database graph on the dashboard.

## alb-5xx: the load balancer itself returned more than 5 errors in 5 minutes

What it means: the load balancer couldn't get an answer from the app. 503 means no healthy tasks, 502 means a broken answer, 504 means a timeout.

Urgency: urgent. With no healthy tasks, the API is down for everyone.

1. Check the targets.

```
$tg = aws elbv2 describe-target-groups --names invoiceflow-dev-api --query "TargetGroups[0].TargetGroupArn" --output text
aws elbv2 describe-target-health --target-group-arn $tg --query "TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]" --output table
```

2. Then follow unhealthy-targets below.

## unhealthy-targets: an API task has failed health checks for 3 minutes

What it means: at least one API task isn't answering /health correctly.

Urgency: if the other task is healthy and customers still get answers, it can wait. ECS replaces unhealthy tasks by itself. If every task is unhealthy, it's urgent, and alb-5xx fires too.

The reason column from the target health command above says where to look.

- Target.Timeout: no answer at all. Check the security groups and that the app listens on 0.0.0.0:8000.
- Target.ResponseCodeMismatch: the app answers, but not with 200. Read the API logs.
- Target.FailedHealthChecks: the app isn't running or keeps crashing. Check the stopped tasks the same way as for the worker.

## Scaling alarms: queue-high and queue-empty

These are not for people. They tell the autoscaler to add or remove worker tasks, and they don't send email. Seeing queue-high in ALARM during a busy period is normal.

## After any incident

Write two or three lines: what happened, how it was found, and what changed so it doesn't happen again. Add them to the "Problems I ran into" section of the README.

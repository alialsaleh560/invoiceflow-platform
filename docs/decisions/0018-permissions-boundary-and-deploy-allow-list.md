# 0018 Cap every app role with a permissions boundary, and limit the deploy role to the project's services

Status: accepted, January 2027

## Context

The pipeline's apply role could create and change any role named invoiceflow-dev-* or invoiceflow-prod-*, including attaching policies to it, and it had PowerUserAccess, which allows every AWS service except IAM. Someone who got a malicious change merged could create a role with AdministratorAccess and hand it to a Lambda function or a server they start, and end up with full control of the account. Checkov flagged this as CKV_AWS_289.

## Decision

Four changes, in this order:

1. A permissions boundary, invoiceflow-workload-boundary, created in the bootstrap. It is the most any app role can ever do: pull the project's images, write its logs, read and write its files, use its queues and read the RDS password.
2. Every role the pipeline creates carries that boundary.
3. The apply role may only create a role or change its permissions if the role carries the boundary. It can never remove a boundary or change the boundary policy, and it can only hand app roles to ECS tasks.
4. PowerUserAccess is replaced by a list of the services the project uses. Launching servers is denied, and Lambda is not on the list.

## Why

- A role's real permissions are what its policies allow and what its boundary allows. Even AdministratorAccess on an app role is capped at the boundary.
- The boundary lives in the bootstrap, which only I apply. If the pipeline could change it, an attacker controlling the pipeline would just raise the ceiling first.
- The order matters. If step 3 came before step 2, the apply role would be forbidden from changing the existing roles, which didn't carry the boundary yet, and the pipeline would break.
- Each layer closes a different path: the boundary caps what a role can do, the PassRole limit stops roles being handed to other services, and the allow-list removes the services that could run attacker code.

## Trade-offs

- A new AWS service for the apps, like Textract in Phase 8, needs a bootstrap change applied by hand before the pipeline can use it: the boundary for the app, and the allow-list for the deploy role. That friction is the point.
- The allow-list can miss something. A missing permission shows up as AccessDenied in the pipeline, and the fix is another bootstrap change.
- Checkov still flags the deploy role's broad write access. Those checks are skipped inline on that one policy, not globally, so they keep running on every app role.

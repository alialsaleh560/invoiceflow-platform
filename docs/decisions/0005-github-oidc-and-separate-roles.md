# 0005 Let GitHub Actions reach AWS with OIDC, through separate plan and apply roles

Status: accepted, December 2026

## Context

The pipeline needs AWS access to plan and apply. Storing access keys in GitHub would mean long-lived secrets that can leak and have to be rotated.

## Decision

- GitHub Actions uses OIDC. Each job gets a short-lived signed token, and AWS exchanges it for temporary credentials that expire after about an hour. No AWS keys are stored anywhere.
- There are two roles, created by hand from the bootstrap folder and never by the pipeline itself.
- The plan role is read-only, plus permission to write lock files in the state bucket. Any branch or pull request of this repository can use it.
- The apply role can change resources, but it can only create IAM roles named invoiceflow-dev-* or invoiceflow-prod-*, and an explicit deny stops it from touching its own invoiceflow-github-* roles. Its trust policy only accepts tokens from the dev, shared and prod GitHub environments.
- Those environments only accept the main branch. Shared and prod need my approval.

## Why

A pull request contains code nobody has reviewed yet. With this setup, a pull request can only plan with read-only access. Even if someone edited the workflow to run an apply, AWS would reject the token, because a pull request's token does not come from a protected environment.

## Trade-offs

- The trust policy has to match GitHub's token format exactly. Newer repositories include the owner and repository IDs in the subject, and my first version was rejected until I matched it.
- Publishing images currently uses the apply role, which can do more than pushing images needs. A push-only role behind its own environment would be tighter. I decided against it for now to keep the setup simple.

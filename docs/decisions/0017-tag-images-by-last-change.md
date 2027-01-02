# 0017 Tag each image with the last commit that changed its service

Status: accepted, January 2027

## Context

Images were tagged with the commit SHA of the merge (see 0008). Every merge has a new SHA, so every merge rebuilt and redeployed every service, even when only Terraform or the pipeline changed. A Checkov fix redeployed the API and the worker for nothing, and every pull request's plan showed their task definitions being replaced.

A pure content hash, like git's hash of the app/<name> folder, would fix that but loses traceability: looking at a running image, I could no longer tell which commit it came from.

## Decision

Each service's image tag is the SHA of the last commit that changed app/<name>, found with `git log -1 --format=%H -- app/<name>`.

## Why

- The tag only changes when the service's own code changes. Unchanged services are not rebuilt and not redeployed, because their task definition stays the same.
- It is still a real commit SHA, so the running image points at the exact commit that last changed that service.
- Build once and promote still holds: dev and prod get the same tag, and tags stay immutable.
- Pull request plans only show task definition changes when a service's code really changed.

## Trade-offs

- Anything outside app/<name> that changes the image is invisible to this rule. The biggest one is the base image: `FROM python:3.12-slim` gets security patches under the same name. The fix is to pin base images by digest, so an update becomes a change in the Dockerfile and triggers a rebuild.
- Different services now run different tags, so "which commit is running" has one answer per service, not one for the whole environment.
- The pipeline needs the full git history (`fetch-depth: 0`) to find each folder's last commit.

# 0009 Pin every Python dependency, including indirect ones

Status: accepted, December 2026

## Context

My requirements files used version ranges. The API passed locally but returned 500 on every health check in ECS. The CI build had resolved opentelemetry-api 1.46.0, an indirect dependency of FastAPI with a breaking change, while my laptop still had 1.45.3 from its cached build layer.

## Decision

- requirements.in keeps the ranges I actually want.
- requirements.txt pins every installed package with ==, generated from an image that works.
- The pipeline smoke-tests both images on every pull request before they can be merged.

## Why

Two builds from the same files now produce the same result, whether they run five minutes or five months apart. Docker freezes the result of a build, but not the build itself. It is the same idea as Terraform's lock file.

## Trade-offs

Upgrades don't happen by themselves anymore. They have to be done on purpose, ideally as pull requests opened by a tool like Dependabot, and tested like any other change.

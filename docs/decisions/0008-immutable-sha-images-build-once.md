# 0008 Tag images with the commit SHA, build them once and promote them

Status: replaced by 0017 (the tag is now the last commit that changed the service, not the merge commit)

## Context

I need to know exactly what code is running in each environment, roll back reliably, and be sure prod runs what was tested in dev.

## Decision

- Every merge builds both images once and tags them with the commit SHA. The ECR repositories are immutable, so a tag can never point to a different image.
- The pipeline passes the same SHA to dev and to prod as an environment variable (TF_VAR_image_tag). Nothing is edited by hand.
- Before prod may start, the pipeline checks that dev is stable and running that exact SHA, and that /health answers over HTTPS.
- Images are pushed as single plain images (provenance attestations off).

## Why

- "What's running?" always has an answer: a commit.
- Rolling back means deploying an older tag.
- Prod never rebuilds anything. It deploys the image that already ran in dev.
- Checking the SHA matters because after an automatic rollback, dev is stable and healthy, just on the old version. Without the check, the pipeline would have promoted a broken release. I proved this with a drill.
- Provenance attestations made ECR store an index plus untagged entries. Scan on push couldn't find the image, and my rule that deletes untagged images could have removed the real one.

## Trade-offs

- Every merge builds and pushes images, even for a change that only touches documentation. Skipping that is planned.
- Pull request plans always show new task definitions, because the tag changes. I read past them to the real changes.

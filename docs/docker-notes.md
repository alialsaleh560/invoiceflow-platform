# Docker notes

Things I learned about Docker while containerizing the invoiceflow API and worker. Written for myself, so I can come back to them before interviews.

## Image and container

An image is a frozen, read-only package: a small Linux, the Python runtime, the libraries, my code and the command to start it. Nothing runs inside an image. It just sits on disk or in a registry.

A container is a running copy of an image. Containers are disposable: you start them, stop them and throw them away. One image can run as many containers as you want, and that's how ECS scales the API to 2 tasks.

docker build makes the image. docker run starts a container from it.

## Layers and the build cache

Every instruction in a Dockerfile that changes files (RUN, COPY) saves a layer. Docker caches each layer and reuses it if nothing above it changed.

The important rule: once one layer changes, every layer after it is rebuilt. The cache is a chain.

That's why the Dockerfile copies requirements.txt first, installs the libraries, and only then copies the code. My code changes all the time and the requirements rarely do, so the slow pip install stays cached.

I tested it. With the right order, a one-line change in main.py rebuilt in 1.8 seconds. With COPY . . above pip install, the same change took 181 seconds, because every code change reinstalled everything.

Order instructions from least to most frequently changed.

## Build context

The last argument of docker build is the build context, the folder Docker sends to the engine. COPY can only take files from inside it. That's why the worker image couldn't copy app/samples: it was outside app/worker. That's a security rule, so a build can't grab random files from your disk.

.dockerignore works like .gitignore and keeps junk such as __pycache__ and .venv out of the context and the image.

## The Dockerfile, line by line

FROM python:3.12-slim starts from an image that already has Python. Slim is a small Debian, about 50 MB instead of 400. It pulls faster and has fewer packages that could carry vulnerabilities.

PYTHONDONTWRITEBYTECODE=1 stops Python from writing .pyc cache files, which are useless in a container.

PYTHONUNBUFFERED=1 makes Python print logs right away instead of holding them in memory. Without it, the last logs before a crash can be lost before they reach CloudWatch, and those are the ones you need.

WORKDIR /app is like cd /app, and it creates the folder if needed.

RUN runs a command during the build, for example pip install. CMD is the command that runs when the container starts. There can be many RUN lines, but only one CMD counts.

useradd and USER appuser make the container run as a normal user instead of root. If someone takes over the app, they have far less power. It's least privilege again, the same idea as IAM.

EXPOSE 8000 doesn't open anything. It's documentation that says the app listens on 8000.

## Exec form vs shell form

CMD ["python", "worker.py"] is the exec form. Python becomes process 1 in the container and receives SIGTERM directly when ECS stops the task, so the worker's graceful shutdown works.

CMD python worker.py is the shell form. It runs through /bin/sh, the shell becomes process 1, and it may not pass SIGTERM on. ECS then waits 30 seconds and kills the container hard.

In the exec form every word is its own string. ["python worker.py"] fails, because Docker looks for a program literally called "python worker.py".

## Ports

The app inside the container must listen on 0.0.0.0, not 127.0.0.1. Inside a container, 127.0.0.1 means only that container, so nothing from outside can reach it. This is the classic "it runs but I can't reach it" bug.

-p 9000:8000 means laptop port 9000 forwards to container port 8000. Left is outside, right is inside, and the right side must match the port the app listens on. You always connect to the left number. With -p 8000:9000 the container runs fine but nobody answers, because the app is on 8000 inside.

On ECS the same idea is containerPort in the task definition and the port on the target group.

## Running containers

--rm deletes the container when it stops, so stopped containers don't pile up.

-d runs it in the background (detached). Then docker logs shows the output and docker stop ends it. ECS always runs containers detached.

Anything after the image name replaces the CMD. That's how I ran the worker in check mode instead of the queue loop:

    docker run --rm -v "${PWD}/app/samples:/data:ro" invoiceflow-worker:local python worker.py --check /data/invoices.csv

-v is a bind mount. It lends a folder from my laptop to the container at runtime, and ro makes it read-only. Test data doesn't belong in an image: COPY bakes files in forever, -v only lends them to one container.

Started is not the same as ready. docker run -d returns as soon as the container starts, and the app needs a second or two to boot. A curl right away gave "Empty reply from server". A short sleep fixed it. That's also why the ALB needs 2 passing health checks and ECS has a health check grace period.

## Exit codes

0 means it finished normally. 1 usually means the app crashed with an error. 137 means it was killed, often for running out of memory or after ignoring SIGTERM for too long. 143 means it stopped politely after SIGTERM.

ECS shows these when a task stops, so they're the first clue.

Memory is not image size. A small image can still use a lot of RAM. If a Fargate task goes over its memory limit, the container is killed with 137 and the service starts a new one.

## The engine

The docker command is only a client. The real work happens in the engine (daemon), which on Windows runs inside Docker Desktop on WSL 2. "failed to connect to the docker API" means Docker Desktop isn't running. docker version shows both Client and Server when everything is up. I start Docker Desktop at the beginning of every session now.

## Registries, ECR and tags

A registry stores and shares images. Docker Hub is public, and ECR is AWS's private one.

To push or pull with ECR, Docker needs a short-lived password (12 hours):

    cmd /c "aws ecr get-login-password --region eu-central-1 | docker login --username AWS --password-stdin 482112969377.dkr.ecr.eu-central-1.amazonaws.com"

I run it through cmd because Windows PowerShell 5.1 changes text piped into another program and the login fails with 400 Bad Request. PowerShell 7 doesn't have this problem. The same issue hits redirecting output with >, which writes UTF-16, so I use Set-Content -Encoding ascii for files.

The tag is the part after the colon. I tag images with the commit SHA, never latest. The SHA tells me exactly which code is running, a rollback is just an older tag, and a restarted task always gets the same image. My repositories are immutable, so a tag can never be pointed at a different image. Pushing the same tag twice fails, so the pipeline checks first and skips if the image is already there.

In CI the pull request build only checks that the image builds. It runs on a throwaway runner with no AWS access, and the image is deleted with the runner. The real build and push happen after the merge.

## Provenance attestations

Newer Docker versions push three things instead of one: an image index, the real image, and an attestation that records how the image was built. In ECR that showed up as one tagged entry and two untagged ones.

Two problems came from that. ECR's scan on push couldn't find an image behind my tag, because the tag pointed at the index. And my lifecycle rule that deletes untagged images after 7 days could have deleted the real image. Building with --provenance=false pushes one plain image and fixes both.

## Scanning and CVEs

A CVE is a public ID for a known security bug. ECR basic scanning checks OS packages in the image against these lists. My first scan showed 13 HIGH, mostly in Debian packages from the base image, many with no fix released yet.

Don't panic and don't ignore it, triage. Check which package each finding is in and whether a fix exists. Block a deploy on serious findings that have a fix, rebuild regularly to pick up patches, and consider a smaller base image. Amazon Inspector (enhanced scanning) also checks Python packages and rescans continuously, but it costs money.

## Reproducible builds and the 503

The API passed locally but failed every health check on ECS with a 500. The image from ECR had opentelemetry-api 1.46.0 and my local image had 1.45.3. It isn't even in my requirements, it's a dependency of FastAPI (a transitive dependency), and 1.46.0 had a breaking change.

pip picks the newest version allowed at build time. My requirements used ranges, CI built a couple of hours after me, and a new release had come out in between. My laptop never noticed because the pip install layer was cached.

Docker freezes the result of a build, but two builds can still differ if the inputs aren't pinned. Now requirements.in keeps the ranges I want, and requirements.txt pins every package with ==, taken from the image that worked. It's the same idea as .terraform.lock.hcl. Upgrades become deliberate pull requests.

How I found it, in order: target health said 500, the logs showed a TypeError in library code, I pulled the exact ECR image and got the same 500 locally, and diffing pip freeze between the two images showed one line.

## CPU architecture

GitHub's runners build x86 images. Fargate can also run ARM (Graviton), which is cheaper, but an x86 image on ARM dies right away with "exec format error". Using ARM means building ARM or multi-architecture images with docker buildx.

## Commands I keep using

    docker build -t invoiceflow-api:local app/api
    docker run --rm -p 8000:8000 invoiceflow-api:local
    docker images
    docker history invoiceflow-api:local
    docker ps
    docker logs <name>
    docker exec -it <name> sh
    docker stop <name>
    docker run --rm <image> pip freeze
    Compare-Object (Get-Content local.txt) (Get-Content ecr.txt)

#!/usr/bin/env bash
# Checks that every service in an environment runs the image the pipeline
# expects, then that the API answers through the load balancer.
#
# Usage: verify-deploy.sh <dev|prod>
# Needs TF_VAR_image_tags: a JSON map of service -> expected image tag.
set -euo pipefail

env="$1"
cluster="invoiceflow-$env"
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
services=$(yq '(keys)[]' "$repo_root/infra/envs/$env/services.yaml")

names=""
for svc in $services; do
  names+="$cluster-$svc "
done

echo "Waiting for $names to be stable"
aws ecs wait services-stable --cluster "$cluster" --services $names

for svc in $services; do
  expected=$(echo "$TF_VAR_image_tags" | jq -r --arg s "$svc" '.[$s]')
  td=$(aws ecs describe-services --cluster "$cluster" --services "$cluster-$svc" \
         --query "services[0].taskDefinition" --output text)
  img=$(aws ecs describe-task-definition --task-definition "$td" \
          --query "taskDefinition.containerDefinitions[0].image" --output text)
  echo "$cluster-$svc runs $img"
  if [[ "$img" != *":$expected" ]]; then
    echo "$cluster-$svc should run :$expected. Did the deployment roll back?"
    exit 1
  fi
done

curl -fsS --max-time 10 --retry 12 --retry-delay 10 --retry-all-errors \
  "https://$env.invoiceflow.alialsaleh-cloud.com/health"
echo

#!/usr/bin/env bash
# Builds and scans one image. Usage: build.sh <service>
. "$(dirname "$0")/lib.sh"
service=$1
image=$(repository "$service"):$(git -C "$ROOT" rev-parse HEAD)

docker build --pull --tag "$image" \
  --label "org.opencontainers.image.revision=$(git -C "$ROOT" rev-parse HEAD)" \
  "$(build_context "$service")"

# Fails only on critical vulnerabilities that already have a fix.
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro -v boutique-trivy:/root/.cache \
  "$TRIVY_IMAGE" image --quiet --scanners vuln --severity CRITICAL --ignore-unfixed --exit-code 1 "$image"

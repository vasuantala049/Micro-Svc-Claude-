#!/usr/bin/env bash
# Pushes images that build.sh made and records their digests in .digests/. Usage: push.sh <service>...
. "$(dirname "$0")/lib.sh"
azure_login
az acr login --name "$ACR_NAME" --output none
rm -rf "$ROOT/.digests" && mkdir "$ROOT/.digests"

for service in "$@"; do
  image=$(repository "$service"):$(git -C "$ROOT" rev-parse HEAD)
  docker push --quiet "$image"
  docker buildx imagetools inspect "$image" --format '{{.Manifest.Digest}}' > "$ROOT/.digests/$service"
done

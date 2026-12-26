#!/usr/bin/env bash
# Prints the services that need a build, one per line.
#   main:           source differs from the commit running in dev, so a failed build is retried
#   other branches: source differs from main
. "$(dirname "$0")/lib.sh"
cd "$ROOT"

for service in $(services); do
  if [[ ${BRANCH_NAME:-} == main ]]; then
    base=$(python3 deploy/ci/images.py get "$CHART/images-dev.yaml" "$service" commit)
  else
    base=$(git merge-base origin/main HEAD)
  fi
  if [[ -z $base ]] || ! git cat-file -e "$base^{commit}" 2>/dev/null ||
    ! git diff --quiet "$base" HEAD -- "src/$service"; then
    echo "$service"
  fi
done

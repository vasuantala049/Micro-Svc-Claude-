#!/usr/bin/env bash
# Records the pushed images for dev on main, then opens or updates the prod pull request.
. "$(dirname "$0")/lib.sh"
cd "$ROOT"
commit=$(git rev-parse HEAD)
digests=$(mktemp -d)
trap 'rm -rf "$digests"' EXIT
cp .digests/* "$digests/"
azure_login
github_login
remote=${GIT_REMOTE:-https://github.com/$GITHUB_REPOSITORY.git}
chart=deploy/helm/online-boutique

updated=false
for _ in 1 2 3 4 5; do
  git fetch --quiet "$remote" main
  git checkout --quiet --force --detach FETCH_HEAD
  for file in "$digests"/*; do
    python3 deploy/ci/images.py set "$chart/images-dev.yaml" "$(basename "$file")" "$commit" "$(cat "$file")"
  done
  if git diff --quiet; then updated=true; break; fi
  git commit --quiet --message "deploy(dev): ${commit:0:12}" -- "$chart/images-dev.yaml"
  # This fails if someone else pushed in the meantime; start again from the new main.
  if git push --quiet "$remote" HEAD:refs/heads/main; then updated=true; break; fi
  sleep 3
done
$updated || { echo "could not update main after 5 attempts" >&2; exit 1; }

# Prod gets exactly the images that dev runs.
cp "$chart/images-dev.yaml" "$chart/images-prod.yaml"
if git diff --quiet; then echo "prod already matches dev"; exit 0; fi
git commit --quiet --message "deploy(prod): promote ${commit:0:12}" -- "$chart/images-prod.yaml"
git push --quiet --force "$remote" HEAD:refs/heads/promote/prod

github() {
  curl --fail-with-body --silent --show-error --max-time 30 \
    --header @<(printf 'Authorization: Bearer %s' "$GITHUB_TOKEN") \
    --header "Accept: application/vnd.github+json" "$@"
}
api=${GITHUB_API:-https://api.github.com}/repos/$GITHUB_REPOSITORY/pulls
open=$(github "$api?state=open&base=main&head=${GITHUB_REPOSITORY%%/*}:promote/prod" | jq length)
if [[ $open == 0 ]]; then
  jq -n '{title: "Promote dev images to prod", head: "promote/prod", base: "main",
    body: "Check the dev site first. Merging this deploys the images that dev runs to prod.\n\nJenkins updates this pull request after every dev deployment, so review the latest commit."}' |
    github --request POST --data @- "$api" | jq -r .html_url
else
  echo "updated the open prod pull request"
fi

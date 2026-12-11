#!/usr/bin/env bash
# Takes the commit .github/release-ci-commit.sh prints, and prints the URL of
# the CI run of the PR that merged as it when that run already tested the code
# a release from it ships. It did when the run passed on the PR's head and
# every first-parent commit on main that the head lacked is a release commit:
# the run tested the head merged onto main as main stood then, so what it
# lacked from the commit's tree is versions and the changelog. Otherwise says
# why not on stderr and exits 1, and the release-pr workflow waits for the
# commit's own push run instead.
#
# Usage: .github/release-ci-covered.sh <commit>
# Reads GITHUB_REPOSITORY, and the repo's PRs and runs through gh.
set -euo pipefail

# shellcheck source=.github/release-lib.sh
source .github/release-lib.sh

commit=$1

not_covered() {
  echo "Not covered by a PR's run: $1" >&2
  exit 1
}

pr=$(gh api "repos/$GITHUB_REPOSITORY/commits/$commit/pulls" |
  jq -r --arg c "$commit" '.[] | select(.merge_commit_sha == $c) | "\(.number) \(.head.sha)"')
read -r number head <<<"$pr"
[[ -n $number ]] || not_covered "no PR merged as $commit"

run=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yml --event pull_request --commit "$head" \
  --limit 1 --json status,conclusion,url --jq '.[0] // empty | "\(.status) \(.conclusion) \(.url)"')
read -r status conclusion url <<<"$run"
[[ $status == completed && $conclusion == success ]] ||
  not_covered "PR #$number's run on its head $head is ${status:-missing} ${conclusion}${url:+ ($url)}"

git fetch --quiet origin "refs/pull/$number/head"
[[ $(git rev-parse FETCH_HEAD) == "$head" ]] || not_covered "PR #$number's head is no longer $head"
base=$(git merge-base "$head" "$commit^")
lacked=$(non_release_commits "$base..$commit^")
[[ -z $lacked ]] || not_covered "PR #$number's head $head lacked main's ${lacked//$'\n'/ }"
echo "$url"

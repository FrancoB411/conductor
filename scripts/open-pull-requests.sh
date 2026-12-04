#!/usr/bin/env bash
# Prints the number of each open pull request of a Gitea repo, one per line, for check-decision-numbers.sh
# (conductor#106). Fails when the API call fails or does not answer with a JSON list, so the check never passes on an
# empty list by mistake. Reads the Gitea API with GITEA_TOKEN; writes nothing.
# usage: GITEA_TOKEN=... scripts/open-pull-requests.sh <api-base, e.g. https://gitea/api/v1/repos/owner/repo>
#   (exit 0 listed, 1 cannot read)
set -uo pipefail
api=${1:?usage: open-pull-requests.sh <api-base>}
limit=50
page=1
cannot() { echo "cannot read the open pull requests (page $page) from $api: $1" >&2; exit 1; }
while :; do
  body=$(curl -fsS -H "Authorization: token ${GITEA_TOKEN:?GITEA_TOKEN is not set}" \
    "$api/pulls?state=open&limit=$limit&page=$page") || cannot "the API call failed"
  numbers=$(jq -r 'if type == "array" then .[].number else error("no JSON list") end' <<< "$body") && [ -n "$body" ] ||
    cannot "the answer is no JSON list"
  [ -n "$numbers" ] && echo "$numbers"
  [ "$(grep -c . <<< "$numbers")" -ge "$limit" ] || exit 0
  page=$((page + 1))
done

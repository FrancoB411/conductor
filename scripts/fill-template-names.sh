#!/usr/bin/env bash
# Fills the template names the way Gitea does for a new repo, so CI can build and test the template itself.
# Only for dendral/app-template's own CI (a repo made from it has no placeholders left).
# Content: ${REPO_NAME_PASCAL}, ${REPO_NAME_SNAKE}, ${REPO_NAME}. Paths: ${REPO_NAME_SNAKE} in a folder or file name.
set -euo pipefail
cd "$(dirname "$0")/.."

grep -rlZ '[$]{REPO_NAME' --exclude-dir=.git --exclude-dir=.gitea --exclude-dir=scripts --exclude-dir=deps --exclude-dir=_build . \
  | xargs -0 sed -i 's/[$]{REPO_NAME_PASCAL}/AppTemplate/g; s/[$]{REPO_NAME_SNAKE}/app_template/g; s/[$]{REPO_NAME}/app-template/g'

# Deepest paths first, so a folder moves after the files in it.
find . -path ./.git -prune -o -name '*[$]{REPO_NAME_SNAKE}*' -print | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2- \
  | while IFS= read -r path; do
      dir=$(dirname "$path")
      base=$(basename "$path")
      mv "$path" "$dir/${base//'${REPO_NAME_SNAKE}'/app_template}"
    done

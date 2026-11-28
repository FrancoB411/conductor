#!/usr/bin/env bash
# Checks .gitea/template against the files (dendral/app-template's own CI runs it before the names are filled):
#  1. every file that holds a ${REPO_NAME...} name, or has one in its path, is listed, or Gitea leaves the name in;
#  2. no listed file holds a dollar sign except in a ${REPO_NAME...} name, or Gitea's fill changes it too.
# Patterns here: a file path, or "dir/**". Other glob forms: add them here when the template uses them.
set -euo pipefail
cd "${1:-$(dirname "$0")/..}"
status=0

listed() {
  local file=$1 pattern
  while IFS= read -r pattern; do
    case $pattern in
      '' | '#'*) continue ;;
      */'**') [[ $file == "${pattern%'**'}"* ]] && return 0 ;;
      *) [[ $file == "$pattern" ]] && return 0 ;;
    esac
  done <.gitea/template
  return 1
}

while IFS= read -r file; do
  case $file in scripts/* | .gitea/*) continue ;; esac
  [[ -f $file ]] || continue
  holds_name=false
  if grep -q '[$]{REPO_NAME' "$file" 2>/dev/null || [[ $file == *'${REPO_NAME'* ]]; then holds_name=true; fi
  if listed "$file"; then
    if sed 's/[$]{REPO_NAME[A-Z_]*}//g' "$file" | grep -q '[$]'; then
      echo "FAIL: $file is listed in .gitea/template and holds a dollar sign that is not a name" >&2
      status=1
    fi
  elif $holds_name; then
    echo "FAIL: $file holds a template name and is not listed in .gitea/template" >&2
    status=1
  fi
done < <(git ls-files --cached --others --exclude-standard)

[[ $status -eq 0 ]] && echo "template names: ok"
exit $status

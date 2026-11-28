#!/usr/bin/env bash
# Check: scan-needed.sh decides run/skip as the table in dendral/Dendral-Platform#184 says.
cd "$(dirname "$0")" || exit 1
S=./scan-needed.sh
want() { # <expected> <file>...
  local exp=$1; shift
  local got; got=$(printf '%s\n' "$@" | "$S")
  [ "$got" = "$exp" ] || { echo "FAIL: expected $exp, got $got for: $*"; exit 1; }
}
want skip README.md
want skip docs/a/b.png.md test/foo_test.exs test/cassettes/x.json
want skip scripts/seed.sh .gitea/workflows/pr-qa.yml
want run  lib/app_web/router.ex README.md
want run  config/runtime.exs
want run  mix.lock
want run  Dockerfile
want run  brand_new_dir/file.txt
want run  scripts/wait-preview.sh
want run  .gitea/workflows/preview-scans.yml
want run  scripts/scan-needed.sh
want run  lib/app_web/controllers/auth_controller.ex
[ "$(printf '' | "$S")" = run ] || { echo "FAIL: empty list must run"; exit 1; }
echo "scan-needed: all checks passed"

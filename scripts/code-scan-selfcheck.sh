#!/usr/bin/env bash
# Proves the code scan still catches a SQL query built from user input.
# Writes a known-bad file, expects Sobelow to fail naming it, then removes it.
set -u
cd "$(dirname "$0")/.."
bad=lib/zz_selfcheck_bad.ex
trap 'rm -f "$bad"' EXIT
cat > "$bad" <<'EX'
defmodule SelfcheckBad do
  def find(name), do: Ecto.Adapters.SQL.query!(Repo, "SELECT * FROM users WHERE name = '#{name}'", [])
end
EX
out=$(mix sobelow --config 2>&1); rc=$?
[ "$rc" != 0 ] && echo "$out" | grep -q "SQL injection" && echo "$out" | grep -q "$bad" \
  && { echo "code-scan self-check passed"; exit 0; }
echo "FAIL: Sobelow did not flag the known-bad SQL query (exit $rc)"; exit 1

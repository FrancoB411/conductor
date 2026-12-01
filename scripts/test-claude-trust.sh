#!/usr/bin/env bash
# The check of the trust rule against the real Claude Code (conductor#42). The stand-in claude of the tests
# (test/fixtures/shell/claude) copies a belief about Claude Code; this script checks that belief on the claude of PATH.
#
# It makes a temporary HOME with a git clone in it, the way ClaudeCode lays out an Engineer's clone, and runs the real
# claude in a detached tmux session twice:
#   1. Control: the settings file trusts the folder above the clone only. The trust dialog must show. If it does not,
#      the check cannot see the dialog, and it fails.
#   2. Check: the settings file is the one that Settings.accept_dialogs/2 writes for the clone. The trust dialog must
#      not show.
# Claude Code shows the trust dialog before its login screen, so the check needs no login. The script marks the
# onboarding done, so the theme screen does not hide the dialog.
#
# Run it by hand on the workstation: scripts/test-claude-trust.sh. With no claude or tmux on PATH (CI), it skips.
set -euo pipefail

for tool in claude tmux; do
  if ! command -v "$tool" >/dev/null; then
    echo "skip: no $tool on PATH"
    exit 0
  fi
done

cd "$(dirname "$0")/.."
home=$(mktemp -d)
socket="conductor-trust-$$"
# claude can still write to its folder for a moment after tmux stops it, so the clean-up waits and never fails.
trap 'tmux -L "$socket" kill-server 2>/dev/null || true; sleep 1; rm -rf "$home" 2>/dev/null || true' EXIT

folder="$home/engineers"
clone="$folder/conductor-1"
git init --quiet "$clone"
dialog="Yes, I trust this folder"

# Prints the screen of the real claude, started in the clone with HOME set to the temporary home.
screen() {
  tmux -L "$socket" kill-server 2>/dev/null || true
  tmux -L "$socket" new-session -d -s trust -x 200 -y 50 -c "$clone" \
    env -u ANTHROPIC_API_KEY HOME="$home" claude "say hello"
  sleep 6
  tmux -L "$socket" capture-pane -p -t trust
}

# The values that a user who finished the onboarding has, so the theme screen does not show first.
onboarded() {
  jq '. + {theme: "dark", hasCompletedOnboarding: true}' "$home/.claude.json" > "$home/.claude.json.new"
  mv "$home/.claude.json.new" "$home/.claude.json"
}

echo "claude $(claude --version)"

# 1. Control: trust on the folder above the clone.
printf '{"hasSeenAutoModeOutsideReadPrompt": true, "projects": {"%s": {"hasTrustDialogAccepted": true}}}\n' \
  "$folder" > "$home/.claude.json"
onboarded
if ! screen | grep -q "$dialog"; then
  echo "FAIL: control: claude showed no trust dialog with the parent folder trusted; the check cannot see the dialog"
  exit 1
fi
echo "ok: control: trust on the parent folder of a git root does not count, claude shows the trust dialog"

# 2. Check: the settings that Conductor writes for the clone.
rm "$home/.claude.json"
if ! out=$(MIX_ENV=dev mix run --no-start -e \
  ':ok = Conductor.Adapters.Engineer.ClaudeCode.Settings.accept_dialogs(Enum.at(System.argv(), 0), Enum.at(System.argv(), 1))' \
  "$home/.claude.json" "$clone" 2>&1); then
  echo "FAIL: Settings.accept_dialogs/2 did not write the settings file:"
  echo "$out"
  exit 1
fi
onboarded
shown=$(screen)
if grep -q "$dialog" <<< "$shown"; then
  echo "FAIL: claude showed the trust dialog with the settings that Conductor writes for the clone:"
  echo "$shown"
  exit 1
fi
echo "ok: claude shows no trust dialog with the settings that Conductor writes for the clone. Its screen:"
grep -v '^[[:space:]]*$' <<< "$shown"

#!/usr/bin/env bash
# The end-to-end check of conductor#223 against the real Claude Code: an Engineer session that Conductor started holds
# no suggested prompt in its input box after a turn. The stand-in claude of the tests (test/fixtures/shell/claude)
# copies a belief about the setting promptSuggestionEnabled; this script checks that belief on the claude of PATH.
#
# It makes a temporary HOME that holds a copy of the login of the user, and a temporary origin repo. ClaudeCode.start/2,
# the real start of an Engineer, starts two Engineers in a tmux server of their own. Claude Code 2.1.316 suggests a
# prompt (such as "commit this") after some turns that change a file, and never after a turn with a reply only. So each
# Engineer gets a first prompt that changes a file, and the script types a second one.
#   1. Control: the script removes promptSuggestionEnabled from the session settings of conductor#2 after the start.
#      Claude Code reads that file again when it changes. After the second turn, the input box must show a suggestion.
#      If it does not, the check cannot see a suggestion, and it fails.
#   2. Check: conductor#1 keeps the settings that Conductor writes. After the second turn, the input box must be empty:
#      the line `❯` alone.
#
# Run it by hand on the workstation: scripts/test-claude-prompt-suggestions.sh. It sends four short prompts with the
# login of the user. With no claude or tmux on PATH (CI), it skips: a skip is no verdict.
set -euo pipefail

for tool in claude tmux jq; do
  if ! command -v "$tool" >/dev/null; then
    echo "skip: no $tool on PATH, no verdict"
    exit 0
  fi
done

login="$HOME/.claude/.credentials.json"
if [ ! -f "$login" ]; then
  echo "FAIL: no login of Claude Code at $login, no verdict"
  exit 1
fi

cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
home="$tmp/home"
folder="$tmp/engineers"
# A tmux server of its own, in its own socket folder: ClaudeCode runs the plain `tmux`, and the sessions of the real
# Engineers stay out of reach.
export TMUX_TMPDIR="$tmp/tmux"
unset TMUX
# claude can still write to its folder for a moment after tmux stops it, so the clean-up waits and never fails.
trap 'tmux kill-server 2>/dev/null || true; sleep 1; rm -rf "$tmp" 2>/dev/null || true' EXIT

mkdir -p "$home/.claude" "$TMUX_TMPDIR"
cp "$login" "$home/.claude/"
# The values that a user who finished the onboarding has, so the theme screen does not show first.
echo '{"theme": "dark", "hasCompletedOnboarding": true}' > "$home/.claude.json"

git init --quiet --bare "$tmp/origin/conductor.git"
git clone --quiet "$tmp/origin/conductor.git" "$tmp/seed" 2>/dev/null
git -C "$tmp/seed" -c user.name=check -c user.email=check@localhost commit --quiet --allow-empty -m start
git -C "$tmp/seed" push --quiet origin HEAD

# The server holds HOME for each session that it runs, so claude reads the temporary home and not the user's.
env -u ANTHROPIC_API_KEY -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT HOME="$home" tmux -f /dev/null new-session -d -s hold

prompt="Create the file hello.py that prints hello. Then say in one sentence what you did."

echo "claude $(claude --version)"
if ! out=$(MIX_ENV=dev mix run --no-start -e '
  [folder, origin, settings, prompt] = System.argv()
  engineer = Conductor.Adapters.Engineer.ClaudeCode
  config = Keyword.merge(Application.fetch_env!(:conductor, engineer),
    folder: folder, repo_base: origin, claude_settings: settings)
  Application.put_env(:conductor, engineer, config)
  Application.put_env(:conductor, Conductor.Tokens, folder: Path.join(folder, ".tokens"))
  {:ok, _apps} = Application.ensure_all_started(:plug_crypto)
  :ok = Conductor.Tokens.start_secret()
  :ok = engineer.start("conductor#1", prompt)
  :ok = engineer.start("conductor#2", prompt)
' "$folder" "$tmp/origin" "$home/.claude.json" "$prompt" 2>&1); then
  echo "FAIL: ClaudeCode.start/2 did not start the Engineers:"
  echo "$out"
  exit 1
fi

control="$folder/conductor-2/.claude/settings.local.json"
jq 'del(.promptSuggestionEnabled)' "$control" > "$control.new"
mv "$control.new" "$control"

# Waits until the session `$1` ended `$2` turns, and Claude Code had time to suggest a prompt. It counts the line
# "✻ <verb> for <n>s" that Claude Code shows at the end of each turn, in the whole history of the pane.
wait_turns() {
  local session=$1 turns=$2
  for _ in $(seq 120); do
    if [ "$(tmux capture-pane -p -S - -t "$session" | grep -Ec '^✻ .* for [0-9]+s')" -ge "$turns" ]; then
      sleep 20
      return 0
    fi
    sleep 2
  done
  echo "FAIL: $session did not end turn $turns in 4 minutes. Its screen:"
  tmux capture-pane -p -t "$session"
  exit 1
}

# The input line: the last line that starts with the prompt sign, with its trailing spaces cut. Claude Code pads the
# line with a no-break space (UTF-8 bytes C2 A0), so sed first makes each one a plain space.
input_line() { grep '^❯' | tail -n 1 | LC_ALL=C sed -e 's/\xc2\xa0/ /g' -e 's/[[:space:]]*$//'; }

# A suggestion does not come after each turn, so each session gets a second turn that changes a file, as the TechLead
# types it. In the control, Claude Code has read its changed settings by then.
for session in card-conductor-1 card-conductor-2; do
  wait_turns "$session" 1
  tmux send-keys -t "$session" -l "Add a line to hello.py that prints bye. Then say in one sentence what you did."
  tmux send-keys -t "$session" Enter
done
for session in card-conductor-1 card-conductor-2; do wait_turns "$session" 2; done

# 1. Control: no promptSuggestionEnabled in the session settings.
shown=$(tmux capture-pane -p -t card-conductor-2)
line=$(input_line <<< "$shown")
if [ "$line" = "❯" ]; then
  echo "FAIL: control: claude suggested no prompt with promptSuggestionEnabled removed; the check cannot see one:"
  echo "$shown"
  exit 1
fi
echo "ok: control: with promptSuggestionEnabled removed, the input box holds a suggestion: $line"

# 2. Check: the settings that Conductor writes for the Engineer.
shown=$(tmux capture-pane -p -t card-conductor-1)
line=$(input_line <<< "$shown")
if [ "$line" != "❯" ]; then
  echo "FAIL: the input box of the Engineer that Conductor started holds a suggestion: $line"
  echo "$shown"
  exit 1
fi
echo "ok: the input box of the Engineer that Conductor started is empty after its turns. Its screen:"
grep -v '^[[:space:]]*$' <<< "$shown"

#!/bin/sh
# The hook of the tool policy (conductor#72, guides/architecture/tool-policy.md, section 3). Claude Code runs it before
# each tool call of a session (PreToolUse), for the TechLead at each line of its chat (UserPromptSubmit), and for an
# Engineer after its own guard, the auto mode classifier, refused a call (PermissionDenied, conductor#222, section 6),
# with the hook input as JSON on stdin. The ClaudeCode Adapter of Conductor copies it beside the token folder and names it in the
# settings of each session (Conductor.Adapters.Engineer.ClaudeCode.SessionSettings).
#
#   api_hook.sh <hook> <token file> <seconds per address> <API address>...
#
# It sends the input to POST <address>/api/hooks/<hook>?answer=claude_code with the session's token, and tries each
# address in turn until one answers. On a deny of pre_tool_use, the API answers in the form of Claude Code, with the
# `use` line as its reason, and the script prints that answer as it is. It needs only curl: no JSON tool.
# In every other case it prints nothing and exits 0: Claude Code then decides by its settings, whose deny rules still
# refuse each refused command. So a hook that breaks, or an API that does not answer in time, never lets a refused
# command run.
#
# A shell script, not Elixir: a BEAM start takes seconds, and the hook holds the session at each tool call.

hook=$1
token_file=$2
seconds=$3
shift 3

input=$(cat)
token=$(cat "$token_file" 2>/dev/null) || exit 0

reply=""
for address in "$@"; do
  reply=$(printf '%s' "$input" | curl --silent --fail --max-time "$seconds" \
    --header "Authorization: Bearer $token" \
    --header "Content-Type: application/json" \
    --data-binary @- "$address/api/hooks/$hook?answer=claude_code" 2>/dev/null) && break
  reply=""
done

[ "$hook" = pre_tool_use ] || exit 0
# Only a deny prints: any other reply leaves the decision to the settings.
case $reply in
  '{"hookSpecificOutput":'*) printf '%s' "$reply" ;;
esac
exit 0

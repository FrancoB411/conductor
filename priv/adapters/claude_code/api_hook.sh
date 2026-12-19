#!/bin/sh
# The hook of the tool policy (conductor#72, guides/architecture/tool-policy.md, section 3). Claude Code runs it before
# each tool call of a session (PreToolUse); for the TechLead, at each line of its chat (UserPromptSubmit) and at the
# start of its session (SessionStart, conductor#204); for each session at the start of each subagent (SubagentStart,
# conductor#81); and for an Engineer after its own guard, the auto mode
# classifier, refused a call (PermissionDenied, conductor#222); and for each session at the end of each turn (Stop) and
# after each tool call (PostToolUse), so the API scans the reply and the tool output (conductor#226); and for each
# session at each notice (Notification), and for an Engineer at each prompt (UserPromptSubmit) and at each turn that
# ends on an error (StopFailure, conductor#564), so the API keeps the state of the session (conductor#121). The hook input is JSON on stdin. The ClaudeCode Adapter
# of Conductor copies it beside the token folder and names it in the settings of each session
# (Conductor.Adapters.AISession.ClaudeCode.SessionSettings).
#
#   api_hook.sh <hook> <token file> <seconds per address> <API address>...
#
# It sends the input to POST <address>/api/hooks/<hook>?answer=claude_code with the session's token, and tries each
# address in turn until one answers. On a deny of pre_tool_use, the API answers in the form of Claude Code, with the
# `use` line as its reason, and the script prints that answer as it is. For session_start, the API answers with the
# text that the session gets as context, in the same form, and the script prints it as it is; so for subagent_start,
# with the guide (conductor#81), and for a line of the TechLead's chat (user_prompt_submit), with the reminder of the
# detail levels (conductor#310). For stop and
# post_tool_use, the API answers a refusal in the form of Claude Code, and the script prints it as it is. It needs only
# curl: no JSON tool.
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

# Only a deny, the text of a session or subagent start or the reminder of a chat line, or the refusal of a reply or a tool output prints: any other reply leaves
# the decision to the settings. A top-level decision prints only for Stop and PostToolUse, never for PreToolUse.
case $hook:$reply in
  pre_tool_use:'{"hookSpecificOutput":'* | session_start:'{"hookSpecificOutput":'*) printf '%s' "$reply" ;;
  subagent_start:'{"hookSpecificOutput":'*) printf '%s' "$reply" ;;
  user_prompt_submit:'{"hookSpecificOutput":'*) printf '%s' "$reply" ;;
  stop:'{"decision":"block"'* | post_tool_use:'{"decision":"block"'*) printf '%s' "$reply" ;;
esac
exit 0

#!/usr/bin/env bash
# Revertible: yes - reads one file of this user, changes nothing.
# The headersHelper of the gitea MCP entry (conductor#623, first in Dendral-Platform#704): Claude Code runs it before it
# connects to the shared Gitea MCP server and sends the header it prints. The server holds no token of its own, so each
# call runs as the token sent here, read from a file only this user can read.
# The token is in no environment and in no ~/.claude.json. Conductor copies the file and this script into the home of
# each Card user (ClaudeCode.CardHome).
# Prints one JSON object, {"Authorization":"token <token>"}, on stdout for Claude Code alone. On any problem it prints
# nothing on stdout, names the problem (never the value) on stderr and exits 1, so Claude shows the server as failed.
# GITEA_MCP_TOKEN_FILE (tests only) replaces the file.
# Writes to production: none.
set -u
f=${GITEA_MCP_TOKEN_FILE:-$HOME/.config/dendral/gitea-mcp.token}
[ -f "$f" ] && [ ! -L "$f" ] || { echo "gitea-mcp-headers: no token file $f" >&2; exit 1; }
# Only this user may read it: no group or other bit.
mode=$(stat -c %a "$f" 2>/dev/null) || { echo "gitea-mcp-headers: cannot read the mode of $f" >&2; exit 1; }
[[ $mode =~ ^[0-7]00$ ]] || { echo "gitea-mcp-headers: $f is mode $mode, want 600" >&2; exit 1; }
t=$(head -c 256 "$f" | tr -d '[:space:]')
# A Gitea token: 40 hex characters (it needs no JSON escape).
[[ $t =~ ^[0-9a-f]{40}$ ]] || { echo "gitea-mcp-headers: $f does not hold one Gitea token" >&2; exit 1; }
printf '{"Authorization":"token %s"}\n' "$t"

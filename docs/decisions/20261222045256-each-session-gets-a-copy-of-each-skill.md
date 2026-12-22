# Each Session Gets a Copy of Each Skill of dendral/guides

**Date:** Sun 2026-12-20

**Status:** accepted. The Owner asked for a skill that is installed in each session and "stays in sync with the skill
in the guide"
([card 624: Conductor copies each skill of dendral/guides into every session at its start, instead of a skill that each session lacks or holds as a stale hand copy](https://git.dendral.net/dendral/conductor/issues/624)).

## Context

Claude Code reads the skills of its Linux user from `~/.claude/skills/` when a session starts. dendral/guides is the one
home of each skill. Each Engineer runs as the Linux user of its Card, in a new home.

## Decision

The TechLead chose this in the plan of the Card, and the Owner approved it with the move of the Card into Build.

The Claude Code Adapter copies each skill of dendral/guides at master into the home of the session's Linux user, at each
write of the session's settings and at each start of the TechLead. A marker file in each copied folder names the commit
and a digest of the files. Conductor changes and removes only a folder that holds the marker.

- Rejected: a hand copy into each session. It drifts, and each Card has a new home.
- Rejected: a link to a local clone of dendral/guides. A Card's Linux user cannot read the TechLead's clone, and the
  clone needs its own updates.
- Rejected: a copy into `.claude/skills/` of the Card's clone. An Engineer could commit the files.
- Rejected: a marker with the commit alone. The archive read names no commit, so each write of the settings would need
  one more read for each skill.

## Consequences

- The AI Session Adapter calls the GitHost Adapter. It is the one Adapter that calls another.
- A changed skill reaches a running session at its next start, Fresh Start or compaction.
- A session starts without a new skill when the GitHost does not answer. The server log names the failed read.

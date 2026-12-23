# The Version Stands in mix.exs, and a Test Compares It With the Release Tags

**Date:** Wed 2026-12-23

**Status:** accepted.

## Context

`mix.exs` said version 0.1.0 after the release v0.2.0. The Docs and the MCP server show this version, so both named an
old release. Nothing compared the version with the release tags.

## Decision

The TechLead picked this option in
[card 729: Conductor calls itself 0.2.1 in its Docs and its MCP server, and CI fails a release tag that differs from the version, instead of 0.1.0 since the first release](https://git.dendral.net/dendral/conductor/issues/729).
The Owner approved the Card with the move into Build.

The version stays one number in `mix.exs`. One test compares it with the release tags of the clone. The version is
right when it is newer than the newest release tag, or when its own tag is on the commit under test.

## Alternatives

- **Read the version from the newest git tag at build time.** Rejected: a build with no `.git` folder, such as the
  Docker image, then has no version.

## Consequences

- `master` names the next release, not the last one.
- After a release, CI fails each pull request that changes code, until `mix.exs` names the next version.
- A clone with no release tag skips the test and says why.

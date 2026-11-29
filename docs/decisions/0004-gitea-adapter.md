# 0004: Conductor Reads and Merges Only the Cards of One Gitea Project, With the Role Tokens of the Harness

**Date:** Sat 2026-11-28

## Context

Card 4 (`dendral/conductor#15`) built the loop against an in-memory test GitHost. `dendral/conductor#17` connects it to Gitea.
The harness merges the Cards of its own `Cards` board. If Conductor merged a Card of that board, two systems would merge the same pull request.
A Gitea issue holds no project field, so an issue alone does not tell which board holds it.
Only the reviewer and the Owner may merge (the branch rule of each repo).
The Owner decided three points (Sat 2026-11-28): no new account and no new token, no test environment and no new repo, and the config names the project by its title.

## Decision

1. **One project.** `Conductor.Adapters.GitHost.Gitea` reads one Gitea project, named by its title in config (`Conductor`). It finds a Card's column from the project side: the project, its columns, then the issues of each column.
2. **The merge reads the column first.** `merge/2` merges nothing for a Card in no column of that project, and its error names the project.
3. **The merge names the commit.** `merge/2` sends `head_commit_id`, so Gitea refuses the merge when the pull request has a newer commit than the one CI checked.
4. **A Card's pull request** is the one whose body's first line is `Closes <repo>#<n>` (or `Closes <org>/<repo>#<n>`): the open one first, then the merged one.
5. **The role tokens of the harness.** The reads use `GITEA_TOKEN`. The merge uses the reviewer's token, `GITEA_REVIEWER_TOKEN`. `config/runtime.exs` reads both, and `GITEA_URL`.
6. **Recorded answers.** Each Gitea call is recorded once against the real Gitea, in `test/cassettes/gitea_*.json`. The filters remove the `Authorization` header, tokens and email addresses. The tests replay only, so no test sends a request to the real Gitea.

## Alternatives

- **A new Gitea account and token for Conductor.** Rejected by the Owner: the role tokens of the harness already have the rights.
- **Read the Card's column from the issue.** Not possible: a Gitea issue holds no project field.
- **A test Gitea or a test repo for the recordings.** Rejected by the Owner: the reads use the real `Conductor` project, the refused merge uses an open pull request with a wrong commit, and the merge that works uses a throwaway pull request from `cassette-branch` into `cassette-master`.
- **Share the Gitea module of the harness.** Rejected: the apps share no code. Conductor makes the same Gitea calls in its own module.

## Consequences

- Conductor never merges a Card of the harness's `Cards` board.
- Each read of a column reads the project and all its columns. The Poller card can keep the project and column ids.
- Production needs `GITEA_URL`, `GITEA_TOKEN` and `GITEA_REVIEWER_TOKEN` (in `config/prod-env.names`). A `dendral/Dendral-Platform` card sets them in Terraform before the Poller runs in production.

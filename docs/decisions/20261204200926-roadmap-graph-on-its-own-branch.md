# Conductor Writes the Roadmap Graph on Its Own Branch, Not on Master

This record replaces the pull request and the merge of
[the roadmap graph through the GitHost Adapter](20261204154954-roadmap-graph-through-the-git-host.md). The rest of
that record stays: the GitHost Adapter writes the file, and the fingerprint holds the text and the commit of the file.

## Context

After conductor#73 shipped, each merge made Conductor open and merge a pull request that redraws `ROADMAP-GRAPH.md`.
Each redraw moved master, so every open Card pull request fell behind master again. The `PR current` check then
failed, each branch took master again, and CI ran again for each one. With four Cards in Build, one merge cost four
extra CI runs, and Engineers went idle on a stale pull request (conductor#161).

The Owner weighed three options at the design review: the graph lives outside master, a text-only change to master
does not count as "behind", or redraws are batched.

## Decision

The Owner decided (Fri 2026-12-04): "Do option 1". The graph lives on its own branch, `roadmap-graph`
(`config :conductor, :roadmap`, `branch`).

- **The GitHost Adapter writes the file straight onto the branch.** Its callback `write_file/5` replaces
  `propose_file/4`. It opens no pull request and merges nothing. When the branch is missing, Gitea makes it from
  master first.
- **The GitHost Sensor reads the file on the branch.** `file/3` takes the branch. The fingerprint holds the commit
  of the file on the branch.
- **Master holds no graph file.** `ROADMAP.md` links the file on the branch.
- **No merge of the branch into master.** The Owner: "We can merge it in regularly if we want, to master. But I don't
  think we will need to." A later merge stays possible, because the branch starts from master and holds one file.

## Consequences

- Master moves only for real work, so a redraw puts no open Card pull request behind master.
- A redraw runs no CI: no workflow of `.gitea/workflows` runs on a push to a branch other than master. The full
  Secret Scan runs on each push to master (conductor#376). `test/architecture/roadmap_branch_runs_no_ci_test.exs` fails
  when a workflow adds a push trigger for another branch.
- The Gitea module loses the calls that only the proposal used: the new pull request, the close of a pull request,
  the delete of a branch, and the merge when the checks pass. It gains the make of a branch. The twin answers it.
- No review guards a redraw. The text is drawn from the Gitea dependencies, and the branch holds its history, so a
  revert on the branch undoes a wrong graph.
- An open redraw pull request of the old design (branch `conductor-redraw-ROADMAP-GRAPH-md-*`) is closed by hand, once,
  at the deploy.
- The Progress page of `guides/architecture/ui-and-operations.md` can take the graph over later.

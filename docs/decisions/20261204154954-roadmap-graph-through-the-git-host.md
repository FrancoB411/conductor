# Conductor Redraws the Roadmap Graph Through a Pull Request of the GitHost Adapter

## Context

conductor#73 makes Conductor draw `ROADMAP-GRAPH.md` from the dependencies of the open Cards. The Card says that the
Command writes the file through a pull request, which merges as a green, revertible change. A comment of the TechLead
on the Card says that the Command commits and pushes the file with local Git through the Shell Adapter.

Local Git needs a clone that Conductor owns, a push credential, and a way to open the pull request after the push. The
GitHost Adapter can already open, read and merge pull requests, and Gitea can write a file on a new branch with one
call of its API.

The Card also keys the Command with the hash of the edge list. ObanUniqueJob keeps every job and drops a repeat of a
fingerprint forever (no Pruner). So a graph that changes and then changes back, such as an arrow that comes, goes and
comes back, would get no second write, and the file would stay wrong.

## Decision

The Engineer of conductor#73 decided:

- **The GitHost Adapter writes the file.** Its callback `propose_file/4` writes the text on a new branch from master,
  opens a pull request, and asks the Git host to merge it when its checks pass. CI skips its checks for a diff of text
  only, so the pull request merges with no Owner step. The Command needs no clone, and the Shell Adapter is not used.
- **One open proposal at a time.** The branch name holds the hash of the text. A second run with an open proposal of
  the same text does nothing. A new text closes the older open proposal first, so two proposals never conflict.
- **The fingerprint holds the text and the commit of the file on master.** The GitHost Sensor reads the file on master
  and the commit that last changed it. The CommandPicker picks no Command when master holds the new text already, and
  keys the Command with the hash of the new text and that commit. Each write makes a new commit, so a graph that
  comes back after a write gets a new fingerprint.

## Consequences

- The redraw adds Gitea calls to the Gitea module: the open issues of a repo, the dependencies of an issue, the
  contents of a file, a new file on a branch, a new pull request, the close of a pull request, the delete of a branch,
  and the merge when the checks pass. The Gitea twin answers each of them.
- The reads have recorded real answers in `test/cassettes`. The writes have none: a recording would change the real
  repo. The twin answers them as the Gitea API documents them.
- The merge token asks for the merge when the checks pass. When the branch protection of master needs an approval,
  the pull request waits for the Owner's merge.

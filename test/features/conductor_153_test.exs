defmodule Conductor.Features.Conductor153Test do
  # Pending stubs of card 153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged
  # with no harness step. The design waits on the Owner's decisions of card 150. The Card turns each stub into a
  # Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-153.feature"

  # Card: https://git.dendral.net/dendral/conductor/issues/153
  # Design: guides/architecture/card-lifecycle.md#the-owners-two-approvals (line 143): the move into Build approves a
  # reversible Card and its merge; guides/architecture/card-lifecycle.md#reviewtodone (line 189): the Checks before
  # the merge.
  # Build: the Dendral-Platform Cards go on the Conductor Board (the one org project that config/config.exs names), and
  # Gitea's branch rule of Dendral-Platform drops the four harness gate checks (the Owner's hand step, from a read of
  # the live rule); the Card lists the required checks it keeps.
  # Prove: given a reversible Dendral-Platform Card on the Board (the test GitHost with that repo), when the Owner
  # moves it into Build and its checks pass, then Conductor merges its pull request and the merge needs no harness
  # gate check.
  # Capacity: none. Laws: none.
  @tag card: 153
  pending "A reversible platform Card merges with no harness step"

  # Card: https://git.dendral.net/dendral/conductor/issues/153
  # Design: guides/architecture/card-lifecycle.md#the-owners-two-approvals (line 148), approval 2: the Conductor does
  # not merge a Card with the change/irreversible label; the platform's label and Conductor's become one.
  # Build: nothing new in Conductor when the label of Dendral-Platform is change/irreversible; the test proves the
  # Reversible Check on a platform Card.
  # Prove: given a Dendral-Platform Card with the Irreversible label, when its checks pass, then the Walk stops at
  # Reversible, Conductor does not merge, and after the Owner's merge the Card is Done.
  # Capacity: none. Laws: none.
  @tag card: 153
  pending "An Irreversible platform Card waits for the Owner's merge"

  # Card: https://git.dendral.net/dendral/conductor/issues/153
  # Design: guides/architecture/tool-policy.md#1-the-rule (line 25): a refused command is a deny rule of the Authorizer
  # policy with a use line; the Owner alone applies Terraform (Dendral-Platform AGENTS.md, hard rule 6).
  # Build: a deny rule for terraform apply in the tool policy (lib/conductor/authorizer/tool_policy.ex) for the Engineer
  # Role, whose use line says to show the Owner the full plan and wait for the go-ahead.
  # Prove: given an Engineer of a Dendral-Platform Card, when it runs terraform apply, then the hook refuses it with the
  # use line, and terraform plan is allowed.
  # Capacity: none. Laws: none.
  @tag card: 153
  pending "terraform apply stays the Owner's"

  # Card: https://git.dendral.net/dendral/conductor/issues/153
  # Design: guides/architecture/card-lifecycle.md#5-append-only-marker-comments-and-board-sync (line 284), "Board
  # sync": the Conductor acts only on the Cards of its Board, so the platform Cards move to it.
  # Build: the Owner's hand step moves each open Dendral-Platform Card to the Conductor Board, and the harness stops
  # acting on the repo (Dendral-Platform scripts/repo-kinds.txt and its AGENTS.md name Conductor's steps).
  # Prove: given every open Dendral-Platform Card on the Conductor Board (a recorded GitHost answer), when the test
  # reads the harness Cards board, then it holds no open Dendral-Platform Card; the TechLead records the live read on
  # the Card.
  # Capacity: none. Laws: none.
  @tag card: 153
  pending "The harness board retires for Dendral-Platform"
end

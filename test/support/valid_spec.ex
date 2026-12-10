defmodule Conductor.Core.Lifecycle.ValidSpec do
  @moduledoc """
  The walk of a Card whose text breaks no rule of `SpecValid` (conductor#199), and whose open pull request the GitHost
  read as the Gitea Adapter reads it (conductor#408), for the tests of the Checks after `DraftToBuild`.

  `walk/3` puts an empty `:spec` Fact, unless the test's Facts name one, so the walk goes past `SpecValid` as it does
  for a Card whose text passes. For an open pull request with a head, it also puts the `:required_checks` Fact that
  the GitHost Sensor gives at each read of a repo with no CI files, unless the test's Facts name one: it is of the head
  and requires no check. `RequiredChecksReported` fails closed without it. The test sets `ci_commit` on the pull
  request itself, since `CommitMatches` and the fingerprints of the test read it. Only the tests call it, so it lives
  here, not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  alias Conductor.Core.Lifecycle

  @doc """
  The walk of `card` with `facts` and `saved`, with an empty `:spec` Fact unless `facts` names one, and the
  `:required_checks` Fact of an open pull request unless `facts` names one.
  """
  def walk(card, facts, saved),
    do: Lifecycle.walk(card, facts |> Map.put_new(:spec, []) |> required_checks(), saved)

  defp required_checks(
         %{pull_request: %{number: number, head: head, merged: false} = pull} = facts
       )
       when is_integer(number) and is_binary(head),
       do:
         Map.put_new(facts, :required_checks, %{
           card: pull.card,
           commit: head,
           required: [],
           reported: []
         })

  defp required_checks(facts), do: facts
end

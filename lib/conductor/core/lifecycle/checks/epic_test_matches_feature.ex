defmodule Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature do
  @moduledoc """
  Passes when the Card is of no open Epic, or when the Epic test on the newest commit of its pull request holds the
  Scenarios of the Epic's newest Feature (conductor#201; guides/architecture/card-lifecycle.md, "Epic done").
  `Conductor.Core.Epic.matches?/3` compares them. A `:gap` tag does not fail it: a Card of the Epic may leave Scenarios
  that do not pass yet.

  It gives Fail when the Epic test lacks a Scenario, holds an old one, or is missing: the first Card of the Epic writes
  the Epic test, and the next Card to reach this Check after the Feature changed updates it. Its fix tells the Card's
  Engineer once for each Feature and Epic test (`:notify_engineer`; `Conductor.Core.Lifecycle` makes the
  fingerprint). A merged pull request passes it: the Owner merged it.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  alias Conductor.Core.Epic

  # The Epic of the Card and its Epic test, and the newest commit and the merge of the pull request.
  @impl true
  def facts, do: [:epic, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{
        epic: %{open?: true, scenarios: scenarios, test: test},
        pull_request: %{head: head}
      }),
      do: if(Epic.matches?(scenarios, test, head), do: :pass, else: :fail)

  def check(_facts), do: :pass

  @impl true
  def fix, do: :notify_engineer

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end

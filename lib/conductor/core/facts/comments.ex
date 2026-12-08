defmodule Conductor.Core.Facts.Comments do
  @moduledoc """
  A Fact the GitHost Sensor reads: the Comments of the Owner and the TechLead on a Card and on its pull request, oldest
  first (conductor#57). Each Comment holds its id on the Git host, its text, and where it is: `:card` or
  `:pull_request`. The StateKeeper keeps the newest one as the Card's `:comments` Fact, and a Comment whose id is new
  is an Input for the Card's Engineer (`Conductor.Core.Notices`).

  `of/2` keeps only the Comments of a person. Conductor, the TechLead and the Engineers write with one Git host
  account, so a Comment tells its writer by its marker, as a prompt does (`Conductor.Inputs.Sensors.Engineers`): a
  Comment that Conductor wrote (`from=conductor`, or a marker of its review, its shortcut search or its report of a
  change) or that an Engineer wrote (`from=engineer`) goes. Every other Comment stays.

  So Conductor tells an Engineer only of comments by others (kept by `test/features/conductor_350_test.exs`). The
  Engineer's PreToolUse hook adds `from=engineer` to each comment that an Engineer writes with the Gitea tools
  (`Conductor.Inputs.API.EngineerComment`, conductor#350), so no Engineer can forget the marker.
  """

  @typedoc "One Comment: its id on the Git host, its text, and where it is."
  @type comment :: %{id: pos_integer(), body: String.t() | nil, on: :card | :pull_request | nil}

  @type t :: %__MODULE__{card: String.t(), comments: [comment()]}

  @enforce_keys [:card]
  defstruct [:card, comments: []]

  # The markers of the Comments that Conductor or an Engineer wrote.
  @not_a_person ~r/<!-- (from=conductor|from=engineer|code-review |shortcuts |approved-input-changed )/

  @doc "The `Comments` Fact of `card` from `comments`, all the Comments on it and its pull request: those of a person."
  @spec of(String.t(), [comment()]) :: t()
  def of(card, comments),
    do: %__MODULE__{card: card, comments: Enum.reject(comments, &(&1.body =~ @not_a_person))}
end

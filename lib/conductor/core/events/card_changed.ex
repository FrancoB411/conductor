defmodule Conductor.Core.Events.CardChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the walk of a Card's Transitions gives a new result
  (guides/architecture/loop-and-state.md, section 5). It holds the Card's Stage, the fix Command of the Check that
  stops the Card (nil when none does, or when that Check has no fix), the fingerprint of that Check when its fix runs
  (nil when it does not; conductor#574), the
  Board column of the Card (nil before the Board Sensor reads it), the newest commit of its pull request, which the
  merge names (nil before the Card has one), and the commits of its pull request on which CI
  failed, oldest first. The StateKeeper publishes it too when CI fails on a new commit, with no change of the walk.

  It also holds the Card text and the Epic of the Card with the text of its Feature, from the Facts
  (`Conductor.Core.Facts.card_text_and_epic/1`, conductor#526): `CommandPicker.with_card_text/2` puts them into the
  Commands that read them, so no Command reads the Card or its milestone from the GitHost again.

  It also holds each other input of a fix Command (conductor#574), so the CommandPicker gives the fix every input it
  acts on: `behind`, the newest commit of master that the branch lacks (nil when it has it); `listed`, the shortcut
  tags that the Card lists; and `scenarios`, the hash of the Scenarios of the Epic's Feature and of the Epic test (nil
  with no Epic test).

  `owner_step` holds the Owner step of each failed job of the red newest commit, when every failed job names one
  (`Conductor.Core.Facts.owner_step/1`, conductor#674): the CommandPicker then picks no prompt of red CI and no Fresh
  Start, as only the Owner clears that failure. nil otherwise.
  """

  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{
          card: String.t(),
          stage: Lifecycle.stage(),
          fix: atom() | nil,
          fingerprint: String.t() | nil,
          column: String.t() | nil,
          head: String.t() | nil,
          failed_commits: [String.t()],
          card_text: String.t() | nil,
          epic: String.t() | nil,
          feature: String.t() | nil,
          behind: String.t() | nil,
          listed: [String.t()],
          scenarios: String.t() | nil,
          owner_step: String.t() | nil
        }

  @enforce_keys [:card, :stage]
  defstruct [
    :card,
    :stage,
    :fix,
    :fingerprint,
    :column,
    :head,
    :card_text,
    :epic,
    :feature,
    :behind,
    :scenarios,
    :owner_step,
    failed_commits: [],
    listed: []
  ]
end

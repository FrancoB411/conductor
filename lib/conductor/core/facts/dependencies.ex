defmodule Conductor.Core.Facts.Dependencies do
  @moduledoc """
  A Fact the GitHost Sensor reads for the roadmap (conductor#73; guides/architecture/loop-and-state.md, section 3):
  each open Card of the roadmap milestone with its title and the open Cards it waits on, each open Card outside the
  milestone that one of them waits on, with its title, the milestone with its count of open and closed Cards
  (conductor#302), and the roadmap graph file as its branch holds it now, with the commit that last changed it (nil
  when the branch has no such file). It is a Fact of no one Card: the StateKeeper keeps the newest one.

  For the dependency tray of the Progress page (conductor#465) it also holds `board`: each open Card on the Board and
  each open Card of the roadmap milestone, in any repo of the organization, with its title, the key of its milestone
  (`{repo, title}`, nil for none) and the open Cards it waits on; `milestones`, each milestone that one of them is in,
  by its key, with its count; and `off_board`, the title of each open Card that one of them waits on and that `board`
  does not hold.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Roadmap

  @typedoc "The key of a milestone: its repo and its title."
  @type milestone_key :: {String.t(), String.t()}

  @typedoc "An open Card of the tray: its title, the key of its milestone (nil for none) and the Cards it waits on."
  @type board_card :: %{
          title: String.t(),
          milestone: milestone_key() | nil,
          blockers: [String.t()]
        }

  @type t :: %__MODULE__{
          cards: %{String.t() => Roadmap.card()},
          outside: %{String.t() => String.t()},
          milestone: GitHost.milestone(),
          drawn: String.t(),
          commit: String.t() | nil,
          board: %{String.t() => board_card()},
          milestones: %{milestone_key() => GitHost.milestone()},
          off_board: %{String.t() => String.t()}
        }

  @enforce_keys [:cards, :milestone]
  defstruct [
    :cards,
    :commit,
    :milestone,
    outside: %{},
    drawn: "",
    board: %{},
    milestones: %{},
    off_board: %{}
  ]
end

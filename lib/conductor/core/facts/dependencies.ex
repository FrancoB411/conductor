defmodule Conductor.Core.Facts.Dependencies do
  @moduledoc """
  A Fact the GitHost Sensor reads for the roadmap (conductor#73; guides/architecture/loop-and-state.md, section 3):
  each open Card of the roadmap milestone with its title and the open Cards it waits on, each open Card outside the
  milestone that one of them waits on, with its title, the milestone with its count of open and closed Cards
  (conductor#302), and the roadmap graph file as its branch holds it now, with the commit that last changed it (nil
  when the branch has no such file). It is a Fact of no one Card: the StateKeeper keeps the newest one.

  For the dependency tray of the Progress page (conductor#465) it also holds `board`: each open Card on the Board and
  each open Card of the roadmap milestone, in any repo of the organization, with its title, the key of its milestone
  (its title, nil for none) and the open Cards it waits on; `milestones`, each milestone of the organization, open or
  closed, with its close (conductor#499), and each milestone that one of them is in, by its key, with its id, its page
  and its count over every repo; and `off_board`, the title of each open Card that one of them waits on and that
  `board` does not hold.

  For the milestone graphs (conductor#476, the Milestones panel of conductor#485) it holds `members`: every Card, open
  and closed, of each milestone of the organization, open or closed, and of each milestone that holds an open Card of
  the Board, by the milestone's
  key, each with its title, whether it is open, and the Cards
  it waits on (each Card of the same milestone, open or closed, and each open Card outside it); and `other_blockers`,
  each of those open Cards outside the milestone, with its title and the title of its own milestone (nil for none).

  A milestone is one title in the organization (conductor#483): each repo that holds Cards of it has a milestone of
  that title in the GitHost, and the Fact joins them into one milestone. So `members` holds the Cards of every repo,
  and the count in `milestones` counts them all.

  `read` is what the reader needs to read only the changed Cards at the next pass (conductor#797). The StateKeeper keeps
  it apart from the Fact, so a Card that changes and leaves the graph the same is no change of the Fact.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Roadmap

  @typedoc "The key of a milestone: its title, the same in each repo that holds Cards of it (conductor#483)."
  @type milestone_key :: String.t()

  @typedoc "An open Card of the tray: its title, the key of its milestone (nil for none) and the Cards it waits on."
  @type board_card :: %{
          title: String.t(),
          milestone: milestone_key() | nil,
          blockers: [String.t()]
        }

  @typedoc """
  A Card of a milestone graph: its title, whether it is open, the Cards it waits on, and its column on the Board
  (`"Draft"`, `"Build"` or `"Review"`; nil for a Card in no column that the Sensor reads, conductor#569).
  """
  @type member :: %{
          required(:title) => String.t(),
          required(:open) => boolean(),
          required(:blockers) => [String.t()],
          optional(:column) => String.t() | nil
        }

  @typedoc """
  A milestone of the Fact: a milestone of the GitHost, joined over the repos of its title, and the time of its close,
  nil while it is open (conductor#499). `open_in` names each repo whose milestone of the title is still open, with the
  address of its page (conductor#715). A milestone that the reader reads by its name alone has no close and no
  `open_in`.
  """
  @type milestone :: %{
          required(:id) => pos_integer(),
          required(:title) => String.t(),
          required(:description) => String.t(),
          required(:state) => String.t(),
          required(:url) => String.t(),
          required(:open) => non_neg_integer(),
          required(:closed) => non_neg_integer(),
          optional(:closed_at) => DateTime.t() | nil,
          optional(:open_in) => [%{repo: String.t(), url: String.t()}]
        }

  @typedoc """
  What one pass read (conductor#797): each Card of the organization with its repo milestone, the time of its newest
  change and its blockers (nil when no graph needs them), the Board column of each open Card, each milestone of each
  repo, the newest `updated_at`, from which the next search starts, and the time of the last full read. A Card is
  `settled?` when the search ran in a later second than its newest change.
  """
  @type read :: %{
          cards: %{
            String.t() => %{
              title: String.t(),
              open: boolean(),
              milestone: {String.t(), pos_integer()} | nil,
              updated_at: DateTime.t(),
              settled?: boolean(),
              blockers: [GitHost.blocker()] | nil
            }
          },
          columns: %{String.t() => String.t()},
          milestones: [GitHost.repo_milestone()],
          since: DateTime.t(),
          full_at: DateTime.t()
        }

  @type t :: %__MODULE__{
          cards: %{String.t() => Roadmap.card()},
          outside: %{String.t() => String.t()},
          milestone: GitHost.milestone(),
          drawn: String.t(),
          commit: String.t() | nil,
          board: %{String.t() => board_card()},
          milestones: %{milestone_key() => milestone()},
          off_board: %{String.t() => String.t()},
          members: %{milestone_key() => %{String.t() => member()}},
          other_blockers: %{String.t() => %{title: String.t(), milestone: String.t() | nil}},
          read: read() | nil
        }

  @enforce_keys [:cards, :milestone]
  defstruct [
    :cards,
    :commit,
    :milestone,
    :read,
    outside: %{},
    drawn: "",
    board: %{},
    milestones: %{},
    off_board: %{},
    members: %{},
    other_blockers: %{}
  ]
end

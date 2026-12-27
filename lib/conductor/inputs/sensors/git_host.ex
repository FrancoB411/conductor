defmodule Conductor.Inputs.Sensors.GitHost do
  @moduledoc """
  Reads a Card (guides/architecture/modules.md, section 1): first the open Cards that it waits on, each with its
  column and the time it entered that column, which it sends as a `Blockers` Fact (conductor#122), then the Epic of its
  milestone, with the text of its Feature and the Epic test on the newest commit of its pull request, which it sends as
  an `Epic` Fact (conductor#201, conductor#526), then its text, its labels and the state of its issue, which it
  sends to the StateKeeper as a `Card` Fact, then the newest code review in the comments that Conductor wrote on it,
  which it sends as a `CodeReview` Fact (conductor#165), the Score rows of its reviews, which it sends as a
  `ReviewScores` Fact (conductor#210), and the shortcut tags that its text lists with the newest search for them, which
  it sends as a `Shortcuts` Fact (conductor#198), and the approval of its move into Build with its reported changes,
  which it sends as an approval marker Fact (conductor#543), and the comments with a marker that Conductor did not
  sign, which it sends as an unsigned comments Fact (conductor#760), then its pull request, its CI result
  and the files it changes, which it sends as a `PullRequest` Fact, after the checks that master requires of it and
  those that reported on its newest commit, as a `RequiredChecks` Fact (conductor#122). For a green branch that lacks a
  commit of master, it also reads what master gained (`GitHost.NewerMasterReader`, conductor#777). The Comments of the Owner and the TechLead on the Card and its pull
  request, which it sends as a `Comments` Fact (conductor#57), come before the text, the review and the pull request: so
  no walk merges a green pull request ahead of a Comment of the same read (conductor#696). The text and the review come first, so the StateKeeper knows the Card's label
  and its review before it reads a green pull request. It reads through the GitHost Adapter and changes nothing.

  `read_dependencies/0` reads the dependencies of the open Cards of the roadmap milestone and of the open Cards on the
  Board, the count of each of their milestones, and the roadmap graph file on its branch, and sends them as one
  `Dependencies` Fact (conductor#73, conductor#161, conductor#302, conductor#465).
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Blockers
  alias Conductor.Core.Facts.Card
  alias Conductor.Inputs.Sensors.GitHost.DependencyReader
  alias Conductor.Inputs.Sensors.GitHost.MarkerReader
  alias Conductor.Inputs.Sensors.GitHost.NewerMasterReader
  alias Conductor.Inputs.Sensors.GitHost.PullRequestReader
  alias Conductor.Runtime.StateKeeper

  @doc """
  Reads the text, the labels, the newest code review, the pull request and the Comments of `card`, and sends them to
  the StateKeeper.
  """
  @spec read(String.t()) :: :ok
  def read(card) do
    # The blockers come before the text, so no walk of a Card that the Owner moved passes DraftToBuild before
    # NoBlockers reads them (conductor#122).
    :ok = StateKeeper.update(read_blockers(card))
    {:ok, text} = GitHost.card(card)

    {pull_request, epic, comments, required, timeline} =
      PullRequestReader.read(card, text.body, text.milestone)

    # The Epic Fact comes before the text, so the start of an Engineer that the text moves into Build holds the Epic
    # (conductor#526), and before the pull request, so the merge of a Card of an Epic finds it (conductor#201).
    :ok = StateKeeper.update(epic)
    :ok = StateKeeper.update(comments)

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: text.body,
        labels: text.labels,
        label_ids: text.label_ids,
        updated_at: text.updated_at,
        state: text.state
      })

    :ok = read_markers(card, text.body, timeline)
    if required, do: :ok = StateKeeper.update(required)
    StateKeeper.update(NewerMasterReader.read(pull_request))
  end

  # The open Cards that `card` waits on, each with its column and the time it entered it (conductor#122).
  defp read_blockers(card) do
    {:ok, blockers} = GitHost.blockers(card)

    %Blockers{
      card: card,
      open:
        for %{open: true, card: blocker, title: title} <- blockers do
          {:ok, place} = GitHost.column_since(blocker)
          %{card: blocker, title: title, column: place.column, since: place.since}
        end
    }
  end

  # The newest code review of the Card, from the markers of Conductor's own comments; no Fact for a Card with none.
  # Then the Score rows of its reviews, for the weekly refactor list (conductor#210); no Fact for a Card with none.
  # Then the shortcut tags that the Card fixes, and the newest search for them, for every Card (conductor#198).
  # Then the approval of the Card and its reported changes, for every Card (conductor#543): `timeline`, the comments and
  # the moves of the Card, tells whether a later move ended that approval (conductor#740).
  # First the comments with a marker and no valid signature, for every Card (conductor#760).
  defp read_markers(card, body, timeline) do
    {:ok, %{review: review, scores: scores, shortcuts: shortcuts} = read} =
      MarkerReader.read(card, body, timeline)

    :ok = StateKeeper.update(read.unsigned)
    if review, do: :ok = StateKeeper.update(review)
    if scores.scores != [], do: :ok = StateKeeper.update(scores)
    :ok = StateKeeper.update(shortcuts)
    StateKeeper.update(read.approval)
  end

  @doc """
  Reads the dependencies of the open Cards of the roadmap milestone and of the open Cards on the Board, with their
  milestones and the roadmap graph file (`GitHost.DependencyReader.read/1`), and sends them to the StateKeeper as one
  `Dependencies` Fact (conductor#73, conductor#465). It passes the roadmap that the StateKeeper keeps, so the reader
  reads the Cards of a closed milestone once (conductor#499). A failed read of it fails the pass, as a failed read of
  the GitHost does.
  """
  @spec read_dependencies() :: :ok
  def read_dependencies do
    {:ok, kept} = StateKeeper.roadmap()
    StateKeeper.update(DependencyReader.read(kept))
  end
end

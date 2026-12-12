defmodule Conductor.Inputs.Sensors.GitHost do
  @moduledoc """
  Reads a Card (guides/architecture/modules.md, section 1): first the open Cards that it waits on, each with its
  column and the time it entered that column, which it sends as a `Blockers` Fact (conductor#122), then its text, its labels and the state of its issue, which it
  sends to the StateKeeper as a `Card` Fact, then the newest code review in the comments that Conductor wrote on it,
  which it sends as a `CodeReview` Fact (conductor#165), the Score rows of its reviews, which it sends as a
  `ReviewScores` Fact (conductor#210), and the shortcut tags that its text lists with the newest search for them, which
  it sends as a `Shortcuts` Fact (conductor#198), then the Epic of its milestone, with the Epic test on the newest
  commit of its pull request, which it sends as an `Epic` Fact (conductor#201), then its pull request, its CI result
  and the files it changes, which it sends as a `PullRequest` Fact, after the checks that master requires of it and
  those that reported on its newest commit, as a `RequiredChecks` Fact (conductor#122), then the Comments of the Owner and the TechLead on the Card and its pull
  request, which it sends as a `Comments` Fact (conductor#57). The text and the review come first, so the StateKeeper knows the Card's label
  and its review before it reads a green pull request. It reads through the GitHost Adapter and changes nothing.

  `read_dependencies/0` reads the dependencies of the open Cards of the roadmap milestone, the milestone's count and the
  roadmap graph file on its branch, and sends them as one `Dependencies` Fact (conductor#73, conductor#161,
  conductor#302).
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Blockers
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Inputs.Sensors.GitHost.MarkerReader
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

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: text.body,
        labels: text.labels,
        label_ids: text.label_ids,
        updated_at: text.updated_at,
        state: text.state
      })

    :ok = read_markers(card, text.body)

    # The Epic Fact comes before the pull request, so the merge of a Card of an Epic finds it (conductor#201).
    {pull_request, epic, comments, required} = PullRequestReader.read(card, text.milestone)
    :ok = StateKeeper.update(epic)
    if required, do: :ok = StateKeeper.update(required)
    :ok = StateKeeper.update(pull_request)
    StateKeeper.update(comments)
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
  defp read_markers(card, body) do
    {:ok, %{review: review, scores: scores, shortcuts: shortcuts}} = MarkerReader.read(card, body)
    if review, do: :ok = StateKeeper.update(review)
    if scores.scores != [], do: :ok = StateKeeper.update(scores)
    StateKeeper.update(shortcuts)
  end

  @doc """
  Reads each open Card of the roadmap milestone with the Cards it waits on, the milestone's count, and the roadmap graph
  file on the roadmap branch, and sends them to the StateKeeper as one `Dependencies` Fact. The config names the repo,
  the milestone, the branch and the file (`config :conductor, :roadmap`). A closed blocker goes. An open blocker
  outside the milestone, of this repo or another, is no Card of the graph: the Fact names it with its title, so the
  graph lists it (conductor#302). The Sensor reads one dependency list for each open Card of the milestone only, on
  each run (the Open Question of conductor#73 sets the bound).
  """
  @spec read_dependencies() :: :ok
  def read_dependencies do
    %{repo: repo, milestone: title, branch: branch, path: path} =
      Map.new(Application.fetch_env!(:conductor, :roadmap))

    {:ok, open} = GitHost.open_cards(repo, title)
    {:ok, milestone} = GitHost.milestone(repo, title)
    {:ok, file} = GitHost.file(repo, branch, path)
    cards = Map.new(open, &with_blockers/1)

    StateKeeper.update(%Dependencies{
      cards: blocker_names(cards),
      outside: outside(cards),
      milestone: milestone,
      drawn: file.text,
      commit: file.commit
    })
  end

  defp with_blockers(%{card: card, title: title}) do
    {:ok, blockers} = GitHost.blockers(card)
    {card, %{title: title, blockers: for(%{open: true} = blocker <- blockers, do: blocker)}}
  end

  # Each Card keeps the names of its blockers only.
  defp blocker_names(cards),
    do:
      Map.new(cards, fn {card, %{title: title, blockers: blockers}} ->
        {card, %{title: title, blockers: for(blocker <- blockers, do: blocker.card)}}
      end)

  # The title of each open blocker that is no open Card of the milestone.
  defp outside(cards),
    do:
      for(
        {_card, %{blockers: blockers}} <- cards,
        %{card: card, title: title} <- blockers,
        not Map.has_key?(cards, card),
        into: %{},
        do: {card, title}
      )
end

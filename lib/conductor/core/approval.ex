defmodule Conductor.Core.Approval do
  @moduledoc """
  The Owner's approval of a Card (guides/architecture/card-lifecycle.md, "The Owner's two approvals"; conductor#84).
  The Owner's move into Build approves the Card as it stands: its Story, its `change/irreversible` label or the lack
  of it, and the locked files of its repo that its text names. For a reversible Card, the move also approves the merge. The
  Owner merges an Irreversible Card.

  `approve/1` alone decides that the Owner moved the Card out of Draft, by one rule: the Card is on the Board and not
  in Draft (conductor#560). It holds no list of the later columns, so no second part of Conductor answers the question
  (guides/architecture/loop-and-state.md, section 1). It records the approved inputs: a copy of the Card's `:card` Fact
  as its `:approved` Fact, the first time the Facts hold the Card's text in such a column. The Check `MovedIntoBuild`
  passes on that Fact. A Card that goes back to Draft, or off the Board, loses its copy, so the next move into Build
  approves the Card as it then stands. `changes/1` compares the Card's newest inputs with that
  copy. Each change goes on the Card as one comment, and the Card goes on: the Owner stops it with a move back to
  Draft. The Check `Reversible` reads the newest label, so a Card that becomes Irreversible waits on the Owner's
  merge.

  `unnamed_locked_files/2` gives the locked files that the Card's Implementation Plan does not name: the tool policy
  denies an Engineer each of them (guides/architecture/tool-policy.md, section 1; conductor#126).
  """

  alias Conductor.Core.Facts.Card

  @typedoc """
  One change of an approved input: what changed (`:story`, `:label` or `:locked_file`), the key that names this
  change of the Card once (the fingerprint of its comment), and the text of its comment.
  """
  @type change :: %{input: :story | :label | :locked_file, key: String.t(), text: String.t()}

  # The columns of a Card that the Owner has not moved out of Draft: Draft, and no column of the Board. Every other
  # column comes after Draft: the one rule of the Owner's approval (conductor#560).
  @not_moved [nil, "Draft"]

  # The files that an Engineer changes only with the Owner's approval, for each repo of the Board (conductor#99): the
  # repo's own list in config, or the app template's list for a repo with none. Config gives them at compile time, so
  # changes/1 stays a pure function.
  @config Application.compile_env!(:conductor, __MODULE__)
  @locked_files Keyword.fetch!(@config, :locked_files)
  @app_template_files Keyword.fetch!(@config, :app_template_files)

  # The end of each comment: the Card goes on, and the Owner can stop it.
  @goes_on "The Card goes on. The Owner stops the Card with a move back to Draft."

  @doc """
  `facts` with the Owner's approval recorded: the `:card` Fact copied as the `:approved` Fact, when the Card is on the
  Board and not in Draft, and no approval is recorded yet. A Card in Draft, or on no column of the Board (`nil`), has no
  approval: the Owner's next move into Build approves it again. The Board Sensor reads the column of a Card that left
  Build and Review, so the `Column` Fact of Draft or of no column comes (conductor#58, conductor#98). Facts with no
  column, such as a saved row whose column a migration removed (conductor#79), have no approval either. Facts with no
  `:card` Fact get no approval yet: the Card's text approves the Card when it comes.
  """
  @spec approve(map()) :: map()
  def approve(%{column: column, approved: _approved} = facts) when column not in @not_moved,
    do: facts

  def approve(%{column: column, card: %Card{} = card} = facts) when column not in @not_moved,
    do: Map.put(facts, :approved, card)

  def approve(facts), do: Map.delete(facts, :approved)

  @doc """
  The changes of the Card's approved inputs since the Owner's move into Build, each once: its Story, its label, and
  each locked file of the Card's repo that its pull request changes and that the Card's text did not name at the move.
  [] before the move.
  """
  @spec changes(map()) :: [change()]
  def changes(%{approved: %Card{} = approved, card: %Card{} = card} = facts),
    do:
      story_change(approved, card) ++
        label_change(approved, card) ++ locked_file_changes(approved, facts[:pull_request])

  def changes(_facts), do: []

  defp story_change(approved, card) do
    story = story(card.body)

    if story == story(approved.body),
      do: [],
      else: [
        change(
          :story,
          "story:" <> digest(story),
          "The Story of this Card changed after the move."
        )
      ]
  end

  defp label_change(approved, card) do
    case {irreversible?(approved), irreversible?(card)} do
      {same, same} ->
        []

      {false, true} ->
        [
          change(
            :label,
            "label:irreversible",
            "The Irreversible label came onto this Card after the move. The Card waits on the Owner's merge."
          )
        ]

      {true, false} ->
        [
          change(
            :label,
            "label:reversible",
            "The Irreversible label went off this Card after the move. Conductor merges the Card when its checks pass."
          )
        ]
    end
  end

  defp locked_file_changes(_approved, nil), do: []

  defp locked_file_changes(approved, pull_request) do
    locked = locked_files(approved.card)

    pull_request.files
    |> Enum.filter(&Enum.member?(locked, &1))
    |> Enum.reject(&String.contains?(approved.body, &1))
    |> Enum.map(
      &change(
        :locked_file,
        "locked_file:" <> &1,
        "The pull request of this Card changes the locked file `#{&1}`, which the Card did not name at the move."
      )
    )
  end

  @doc """
  The locked files of the repo of `card` (`<repo>#<n>`) that the `### Implementation Plan` section of `fact`, the
  Card's `Card` Fact, does not name (conductor#126). An Engineer may change a locked file only when the Plan names it
  as a deliverable: a name in another section, such as `### Out of Scope`, does not count. With no Fact, or no Plan,
  each locked file of the repo.
  """
  @spec unnamed_locked_files(String.t(), Card.t() | nil) :: [String.t()]
  def unnamed_locked_files(card, fact) do
    plan = plan(fact)
    Enum.reject(locked_files(card), &String.contains?(plan, &1))
  end

  # The text of the `### Implementation Plan` section of the Card, up to the next `### ` heading; "" with none.
  defp plan(%Card{body: body}) do
    case Regex.run(~r/^### Implementation Plan[ \t]*\n(.*?)(?=^### |\z)/ms, body) do
      [_section, plan] -> plan
      nil -> ""
    end
  end

  defp plan(nil), do: ""

  # The locked files of the repo of `card`, which Conductor names `<repo>#<number>`.
  defp locked_files(card) do
    [repo | _number] = String.split(card, "#", parts: 2)
    repo_files(repo)
  end

  # One clause for each repo with its own list, and the app template's list for every other repo.
  for {repo, files} <- @locked_files do
    defp repo_files(unquote(repo)), do: unquote(files)
  end

  defp repo_files(_repo), do: @app_template_files

  defp change(input, key, what),
    do: %{
      input: input,
      key: key,
      text:
        "<!-- approved-input-changed input=#{input} -->\n" <>
          "Conductor: the Owner moved this Card into Build, and that move approved the Card as it stood. " <>
          what <> " " <> @goes_on
    }

  # The Story of a Card: the gherkin fence under its `### Story` heading, or its whole text when it has none. The kind
  # of line end and the spaces at the end of a line do not count, as in the Fingerprinter.
  defp story(body) do
    body = body |> String.replace("\r\n", "\n") |> String.replace(~r/[ \t]+$/m, "")

    case Regex.run(~r/^### Story\s*\n+```gherkin\n(.*?)^```/ms, body) do
      [_fence, story] -> String.trim(story)
      nil -> String.trim(body)
    end
  end

  defp digest(text),
    do: :crypto.hash(:sha256, text) |> Base.encode16(case: :lower) |> binary_part(0, 12)

  # True when the Card has the `change/irreversible` label (conductor#216).
  defp irreversible?(%Card{labels: labels}), do: Card.irreversible?(labels)
end

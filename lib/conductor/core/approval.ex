defmodule Conductor.Core.Approval do
  @moduledoc """
  The Owner's approval of a Card (guides/architecture/card-lifecycle.md, "The Owner's two approvals"; conductor#84).
  The Owner's move into Build approves the Card as it stands: its Story, its `Irreversible` label or the lack of it,
  and the locked files that its text names. For a reversible Card, the move also approves the merge. The Owner merges
  an Irreversible Card.

  `approve/1` records the approved inputs: a copy of the Card's `:card` Fact as its `:approved` Fact, the first time
  the Facts hold the Card's text in Build or a later column. A Card that goes back to Draft loses its copy, so the next
  move into Build approves the Card as it then stands. `changes/1` compares the Card's newest inputs with that
  copy. Each change goes on the Card as one comment, and the Card goes on: the Owner stops it with a move back to
  Draft. The CheckStep `Reversible` reads the newest label, so a Card that becomes Irreversible waits on the Owner's
  merge.
  """

  alias Conductor.Core.Facts.Card

  @typedoc """
  One change of an approved input: what changed (`:story`, `:label` or `:locked_file`), the key that names this
  change of the Card once (the fingerprint of its comment), and the text of its comment.
  """
  @type change :: %{input: :story | :label | :locked_file, key: String.t(), text: String.t()}

  # The columns of a Card that the Owner moved into Build.
  @moved ["Build", "Review", "Done"]

  # The label of a Card whose change cannot be undone (guides/ubiquitous-language.md), in any case: conductor has
  # `Irreversible`, and the org has `irreversible`, which every repo can use.
  @irreversible "irreversible"

  # The files that an Engineer changes only with the Owner's approval: the copies that every app holds from the app
  # template (AGENTS.md, engineering-guidelines.md).
  # shortcut: one list for every repo of the Board, a list for each repo in config when a Card needs one (upgrade
  # Card: the TechLead files it, from the review of conductor#84)
  @locked_files ["AGENTS.md", "PHOENIX.md", "engineering-guidelines.md"]

  # The end of each comment: the Card goes on, and the Owner can stop it.
  @goes_on "The Card goes on. The Owner stops the Card with a move back to Draft."

  @doc """
  `facts` with the Owner's approval recorded: the `:card` Fact copied as the `:approved` Fact, when the Card is in
  Build or a later column and no approval is recorded yet. A Card in another column, such as Draft, has no approval:
  the Owner's next move into Build approves it again. Other `facts` stay as they are.

  shortcut: the Board Sensor reads no Card in Draft, so in production no `Column` Fact of Draft comes and a Card that
  comes back keeps its first copy. Upgrade Card: the withdraw to Draft (ADR 0024, Consequences), which the TechLead
  files from the review of conductor#84.
  """
  @spec approve(map()) :: map()
  def approve(%{column: column} = facts) when column not in @moved,
    do: Map.delete(facts, :approved)

  def approve(%{approved: _approved} = facts), do: facts

  def approve(%{card: %Card{} = card, column: column} = facts) when column in @moved,
    do: Map.put(facts, :approved, card)

  def approve(facts), do: facts

  @doc """
  The changes of the Card's approved inputs since the Owner's move into Build, each once: its Story, its label, and
  each locked file that its pull request changes and that the Card's text did not name at the move. [] before the move.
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

  # Erlang's cover cannot instrument `file in @locked_files` outside a guard: the expansion of `in` on a literal list
  # gives "variable unsafe in case", and the CI coverage step fails. Enum.member?/2 gives the same answer.
  defp locked_file_changes(approved, pull_request) do
    pull_request.files
    |> Enum.filter(&Enum.member?(@locked_files, &1))
    |> Enum.reject(&String.contains?(approved.body, &1))
    |> Enum.map(
      &change(
        :locked_file,
        "locked_file:" <> &1,
        "The pull request of this Card changes the locked file `#{&1}`, which the Card did not name at the move."
      )
    )
  end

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

  # True when the Card has the `Irreversible` label, in any case.
  defp irreversible?(%Card{labels: labels}),
    do: Enum.any?(labels, &(String.downcase(&1) == @irreversible))
end

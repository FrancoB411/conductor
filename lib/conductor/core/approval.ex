defmodule Conductor.Core.Approval do
  @moduledoc """
  The Owner's approval of a Card (guides/architecture/card-lifecycle.md, "The Owner's two approvals"; conductor#84).
  The Owner's move into Build approves the Card as it stands: its Story, its `change/irreversible` label or the lack
  of it, and the locked files of its repo that its text names. For a reversible Card, the move also approves the merge. The
  Owner approves the merge of an Irreversible Card with the grant line "merge <repo>#<n>" (conductor#652): the TechLead
  spends the grant with the Command `approve_merge`, which writes `merge_text/3` on the Card. The GitHost Sensor reads
  it back, and the approval then holds `merge: true`, on which the Check `Reversible` passes.

  `approve/1` alone decides that the Owner moved the Card out of Draft, by one rule: the Card is on the Board and not
  in Draft (conductor#560). It holds no list of the later columns, so no second part of Conductor answers the question
  (guides/architecture/loop-and-state.md, section 1). It records the approved inputs as the Card's `:approved` Fact,
  and the Check `MovedIntoBuild` passes on that Fact.

  The approved inputs live on the Card, in Conductor's marker comments (conductor#543). The first read of a moved Card
  takes them from its `:card` Fact. `changes/1` then gives one change, the approval, and its comment holds the move
  number, the Story digest, the label and the locked files named. The GitHost Sensor reads that comment back as the
  `:approval_marker` Fact, and the approved inputs come from it. So a restart reads the same approval.

  A Card that goes back to Draft, or off the Board, loses its approval, with the grant of its merge. Its newest approval
  marker then counts no more, so the next move into Build writes a new one. The Card on Gitea holds the proof, so a
  restart does not lose it (conductor#740): `marker/3` reads the moves of the Card with its comments, and a person's
  move after the approval marker ends that approval. Gitea does not name the column of a move, but it names the
  account. Conductor moves a Card forward only, so each move back is a person's. A person's move forward ends the
  approval too, and Conductor asks the Owner again: it cannot tell the two apart. When the Owner and Conductor share
  one Git host account, only `:withdrawn` holds the withdrawal, and a restart loses it.

  `changes/1` compares the Card's newest inputs with the approval. Each change goes on the Card as one comment with its
  key, and the Card goes on: the Owner stops it with a move back to Draft. `Conductor.Core.Events.InputChanged` reports
  no key that a change marker since the approval holds.

  Once Irreversible, the Owner approves the merge (conductor#759). `irreversible?/1` alone says whether the Card ever
  had the label: now, at its approval, or in its history on the Git host. So no change of a label lowers the approval
  that a merge needs. `Conductor.Core.Facts` keeps that one answer as the `:irreversible` Fact, which the Check
  `Reversible` and the Stop of the Card read. A label item of the history names the label by its name of today, so after
  a rename only Conductor's own comments on the Card still prove the label.

  `unnamed_locked_files/2` gives the locked files that the Card's Implementation Plan does not name: the tool policy
  denies an Engineer each of them (guides/architecture/tool-policy.md, section 1; conductor#126).
  """

  alias Conductor.Core.Facts.Card

  @typedoc """
  One change of an approved input: what changed (`:story`, `:label` or `:locked_file`, or `:approved` for the approval
  of a move), the key that names this change of the Card once (the fingerprint of its comment), and the text of its
  comment.
  """
  @type change :: %{
          input: :approved | :story | :label | :locked_file,
          key: String.t(),
          text: String.t()
        }

  @typedoc """
  The approved inputs, the Card's `:approved` Fact: the key of the approval marker (nil before Conductor reads it back),
  the digest of the Story, the label, the locked files that the Card's text named at the move, and whether the Owner
  granted the merge since that move (conductor#652).
  """
  @type inputs :: %{
          required(:key) => String.t() | nil,
          required(:story) => String.t(),
          required(:irreversible) => boolean(),
          required(:named) => [String.t()],
          optional(:merge) => boolean()
        }

  @typedoc """
  The `:approval_marker` Fact of a Card, from Conductor's comments on it: the newest approval, or nil for none and for
  one that a later move of a person ended (conductor#740); the keys of the changes reported after it; the count of
  approvals, one for each move into Build; and whether the history of the Card holds the Irreversible label
  (conductor#759).
  """
  @type marker :: %{
          card: String.t(),
          approval: inputs() | nil,
          reported: [String.t()],
          moves: non_neg_integer(),
          irreversible: boolean()
        }

  @typedoc """
  The comments on a Card, its moves between the columns and the changes of its labels, oldest first (conductor#740,
  conductor#759): the account that did each one, and the text of the comment, nil for a move, or the name of the label
  that came or went.
  """
  @type timeline :: [
          %{by: String.t(), comment: String.t() | nil} | %{by: String.t(), label: String.t()}
        ]

  # The columns of a Card that the Owner has not moved out of Draft: Draft, and no column of the Board. Every other
  # column comes after Draft: the one rule of the Owner's approval (conductor#560).
  @not_moved [nil, "Draft"]

  # The files that an Engineer changes only with the Owner's approval, for each repo of the Board (conductor#99): the
  # repo's own list in config, or the app template's list for a repo with none. Config gives them at compile time, so
  # changes/1 stays a pure function.
  @config Application.compile_env!(:conductor, __MODULE__)
  @locked_files Keyword.fetch!(@config, :locked_files)
  @app_template_files Keyword.fetch!(@config, :app_template_files)

  # The marker of each comment of an approved input that holds a key (conductor#543): its input, its key, and the
  # fields of an approval.
  @marker ~r/<!-- approved-input-changed input=(\w+) key=(\S+)((?: \w+=\S*)*) -->/

  # The end of each comment: the Card goes on, and the Owner can stop it.
  @goes_on "The Card goes on. The Owner stops the Card with a move back to Draft."

  @doc """
  `facts` with the Owner's approval recorded, when the Card is on the Board and not in Draft. The `:approved` Fact is
  the newest approval marker when it counts. Else it stays as it is, or the inputs of the `:card` Fact give it. An
  approval that came from a marker goes when the Card has no such marker any more: a person moved the Card to Draft and
  back between two reads (conductor#740), so the Card as it stands now gives the new one.

  A Card in Draft, or on no column of the Board (`nil`), has no approval: the Owner's next move into Build approves it
  again. Its newest approval marker goes into `:withdrawn`, so that marker counts no more. The Board Sensor reads the
  column of a Card that left Build and Review, so the `Column` Fact of Draft or of no column comes (conductor#58,
  conductor#98). Facts with no column have no approval either. Facts with no `:card` Fact and no marker get no approval yet.
  """
  @spec approve(map()) :: map()
  def approve(%{column: column} = facts) when column not in @not_moved do
    case counted(facts) do
      nil -> facts |> drop_ended() |> keep_or_copy()
      approval -> Map.put(facts, :approved, approval)
    end
  end

  def approve(%{column: _column} = facts), do: facts |> Map.delete(:approved) |> withdraw()

  def approve(facts), do: Map.delete(facts, :approved)

  # The newest approval marker of the Card, when no read of the Card in Draft or off the Board withdrew it.
  defp counted(%{approval_marker: %{approval: %{key: key} = approval}} = facts),
    do: if(key == facts[:withdrawn], do: nil, else: approval)

  defp counted(_facts), do: nil

  # The `:approved` Fact of an approval marker goes when the read of the Card gives no approval marker that counts.
  defp drop_ended(%{approved: %{key: key}, approval_marker: %{approval: nil}} = facts)
       when is_binary(key),
       do: Map.delete(facts, :approved)

  defp drop_ended(facts), do: facts

  defp keep_or_copy(%{approved: _approved} = facts), do: facts
  defp keep_or_copy(%{card: %Card{} = card} = facts), do: Map.put(facts, :approved, inputs(card))
  defp keep_or_copy(facts), do: facts

  defp withdraw(%{approval_marker: %{approval: %{key: key}}} = facts),
    do: Map.put(facts, :withdrawn, key)

  defp withdraw(facts), do: facts

  # The approved inputs of the Card as it stands, before Conductor writes them in a marker.
  defp inputs(%Card{card: card, body: body} = fact),
    do: %{
      key: nil,
      story: digest(story(body)),
      irreversible: labelled?(fact),
      named: Enum.filter(locked_files(card), &String.contains?(body, &1))
    }

  @doc """
  True when the Card of `facts` has the `change/irreversible` label, or ever had it (conductor#759): at its approval,
  or in the history that `marker/3` read. So once Irreversible, a Card stays Irreversible, whoever takes the label off.
  """
  @spec irreversible?(map()) :: boolean()
  def irreversible?(%{card: %Card{} = card} = facts), do: labelled?(card) or had_label?(facts)
  def irreversible?(facts), do: had_label?(facts)

  defp had_label?(%{approved: %{irreversible: true}}), do: true
  defp had_label?(%{approval_marker: %{irreversible: true}}), do: true
  defp had_label?(_facts), do: false

  @doc """
  The `:approval_marker` Fact of `card` from `comments`, the texts of Conductor's comments on it, oldest first, and from
  `timeline`, all the comments on it, its moves and its label changes. A comment written before conductor#543 holds no
  key, and counts as no marker. The newest approval counts no more when `timeline` holds a move after it by another
  account than the one that wrote it (conductor#740). An approval that `timeline` does not hold is newer than its read,
  so it counts.

  `irreversible` is true when a label item of `timeline`, or an approval or a label change in `comments`, names the
  Irreversible label (conductor#759): an add and a removal of the label both prove that the Card had it. No later move
  and no later approval ends it.
  """
  @spec marker(String.t(), [String.t()], timeline()) :: marker()
  def marker(card, comments, timeline) do
    irreversible = Card.irreversible?(for %{label: label} <- timeline, do: label)
    none = %{card: card, approval: nil, reported: [], moves: 0, irreversible: irreversible}

    comments
    |> Enum.flat_map(&Regex.scan(@marker, &1, capture: :all_but_first))
    |> Enum.reduce(none, &read_marker/2)
    |> end_by_move(timeline)
  end

  # The first comment with the key of the approval is the marker: a later copy of its text, by any account, proves
  # nothing about the order.
  defp end_by_move(%{approval: %{key: key}} = marker, timeline) do
    case Enum.drop_while(timeline, &(not approves?(&1, key))) do
      [%{by: conductor} | later] ->
        if Enum.any?(later, &moved_by_person?(&1, conductor)),
          do: %{marker | approval: nil, reported: []},
          else: marker

      [] ->
        marker
    end
  end

  defp end_by_move(marker, _timeline), do: marker

  # A change of a label is no move, so it ends no approval.
  defp moved_by_person?(%{comment: nil, by: by}, conductor), do: by != conductor
  defp moved_by_person?(_comment_or_label, _conductor), do: false

  defp approves?(%{comment: comment}, key) when is_binary(comment),
    do: String.contains?(comment, "input=approved key=#{key} ")

  defp approves?(_move_or_label, _key), do: false

  defp read_marker(["approved", key, fields], marker) do
    fields =
      Map.new(Regex.scan(~r/(\w+)=(\S*)/, fields, capture: :all_but_first), &List.to_tuple/1)

    approval = %{
      key: key,
      story: fields["story"],
      irreversible: fields["label"] == "irreversible",
      named: String.split(fields["named"] || "", ",", trim: true)
    }

    %{
      marker
      | approval: approval,
        reported: [],
        moves: marker.moves + 1,
        irreversible: marker.irreversible or approval.irreversible
    }
  end

  # The Owner's grant of the merge counts for the newest approval only, and only when it names it (conductor#760).
  defp read_marker(["merge", _key, " approval=" <> key], %{approval: %{key: key}} = marker),
    do: put_in(marker.approval[:merge], true)

  defp read_marker(["merge", _key, _fields], marker), do: marker

  # Each change of the label that Conductor reported, on or off, proves that the Card had it (conductor#759).
  defp read_marker(["label", key, _fields], marker),
    do: %{marker | reported: marker.reported ++ [key], irreversible: true}

  defp read_marker([_input, key, _fields], marker),
    do: %{marker | reported: marker.reported ++ [key]}

  @doc """
  The key of the newest approval in `comments`, Conductor's marker comments on `card`; nil for none. The grant of a
  merge names it (conductor#760).
  """
  @spec newest_key(String.t(), [String.t()]) :: String.t() | nil
  def newest_key(card, comments) do
    case marker(card, comments, []).approval do
      %{key: key} -> key
      nil -> nil
    end
  end

  @doc """
  The text of the comment that records the Owner's grant of the merge of `card` (conductor#652), with `line`, the
  Owner's grant line. `approval` is the key of the approval that the grant belongs to, so the grant of an earlier move
  never counts again (conductor#760). The GitHost Sensor reads its marker back, and that approval then holds
  `merge: true`.

      iex> Conductor.Core.Approval.merge_text("c#1", "approved:1", "merge c#1") =~ "input=merge key=merge approval=approved:1"
      true
  """
  @spec merge_text(String.t(), String.t(), String.t()) :: String.t()
  def merge_text(card, approval, line),
    do:
      "<!-- approved-input-changed input=merge key=merge approval=#{approval} -->" <>
        "\nConductor: the Owner approved the merge of #{card} with the grant line \"#{line}\". Conductor updates " <>
        "the branch from master in its turn of the merge queue, and merges the pull request when CI passes. " <>
        "The Owner stops the merge with a move of the Card back to Draft."

  @doc """
  The changes of the Card's approved inputs since the Owner's move into Build: its Story, its label, and each locked
  file of the Card's repo that its pull request changes and that the Card's text did not name at the move. [] before
  the move, and before the GitHost Sensor read Conductor's comments on the Card. While no approval marker of the move
  counts, the one change is the approval itself, keyed by its move number.
  """
  @spec changes(map()) :: [change()]
  def changes(%{approved: %{key: nil} = approved, approval_marker: marker}),
    do: [approval(approved, marker)]

  def changes(%{approved: approved, approval_marker: _marker, card: %Card{} = card} = facts),
    do:
      story_change(approved, card) ++
        label_change(approved, card) ++ locked_file_changes(approved, card, facts[:pull_request])

  def changes(_facts), do: []

  defp approval(approved, marker) do
    move = marker.moves + 1
    label = if approved.irreversible, do: "irreversible", else: "reversible"
    files = for file <- approved.named, do: "`#{file}`"

    %{
      input: :approved,
      key: "approved:#{move}",
      text:
        "<!-- approved-input-changed input=approved key=approved:#{move} story=#{approved.story} " <>
          "label=#{label} named=#{Enum.join(approved.named, ",")} -->\n" <>
          "Conductor: the Owner moved this Card into Build, and that move approved the Card as it stands: " <>
          "its Story (digest #{approved.story}), its label (#{String.capitalize(label)}), and " <>
          named(files) <>
          ". " <>
          had_before(approved, marker) <>
          "Conductor writes one comment for each later change of them. " <> @goes_on
    }
  end

  # The label went off before the move (conductor#759): the approval says that the Card had it.
  defp had_before(%{irreversible: false}, %{irreversible: true, card: card}),
    do: "Before the move, the Card had the Irreversible label. #{once_irreversible(card)} "

  defp had_before(_approved, _marker), do: ""

  defp named([]), do: "no locked file"
  defp named(files), do: "the locked files that it names: " <> Enum.join(files, ", ")

  defp story_change(approved, card) do
    story = digest(story(card.body))

    if story == approved.story,
      do: [],
      else: [
        change(
          :story,
          "story:" <> story,
          "The Story of this Card changed after the move."
        )
      ]
  end

  defp label_change(approved, card) do
    case {approved.irreversible, labelled?(card)} do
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
            "The Irreversible label went off this Card after the move. " <>
              once_irreversible(card.card)
          )
        ]
    end
  end

  defp locked_file_changes(_approved, _card, nil), do: []

  defp locked_file_changes(approved, card, pull_request) do
    locked = locked_files(card.card)

    pull_request.files
    |> Enum.filter(&Enum.member?(locked, &1))
    |> Enum.reject(&Enum.member?(approved.named, &1))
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
        "<!-- approved-input-changed input=#{input} key=#{key} -->\n" <>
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

  # What the merge of `card` waits on after its Irreversible label went off (conductor#759).
  defp once_irreversible(card),
    do: "Conductor merges the Card only on the Owner's line \"merge #{card}\"."

  # True when the Card has the `change/irreversible` label now (conductor#216).
  defp labelled?(%Card{labels: labels}), do: Card.irreversible?(labels)
end

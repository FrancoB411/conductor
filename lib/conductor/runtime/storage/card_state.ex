defmodule Conductor.Runtime.Storage.CardState do
  @moduledoc """
  The saved Facts of one open Card, one row of the `card_states` table (docs/decisions/0011-facts-in-sqlite.md). The
  StateKeeper writes the row when the Card's Facts change, deletes it when the Card reaches Done, and reads every row
  when it starts. Only the StateKeeper calls `Repo` for this table (guides/architecture/boundary.md, rule 11).

  The row holds the Facts only, never the walk: the StateKeeper computes the walk from the Facts again.

  It does not hold the `:code_review` Fact (conductor#165): the GitHost Sensor reads it from the Card's comments on
  each pass, and a RollBack starts the old code on this table, which cannot read a key it does not know
  (guides/architecture/changing-code.md, "When Conductor Needs Two Cards"). After a restart, the walk may pick the
  review of a commit before the Sensor reads it again; the ReviewCode Command then finds the saved review and runs none.
  It does not hold the `:shortcuts` Fact either, for the same reasons (conductor#198): the Sensor reads it from the
  Card's text and comments (`Conductor.Core.Lifecycle.Checks.NoShortcuts` says why no merge comes before that read).

  It does not hold the `:epic` Fact either, for the same reasons (conductor#201): the Sensor reads it from the Card's
  text, its Epic and its pull request on each pass. Right after a restart, `EpicTestMatchesFeature` passes until that
  read, but no merge comes before it, as for `:shortcuts`; and the Sensor sends the `:epic` Fact before the pull
  request, so the merge of a Card of an Epic always finds it.

  It does not hold the `:spec` Fact either (conductor#199), for the same RollBack: `facts/1` computes it again from the
  saved `:card` Fact, as `Conductor.Core.Facts` does.

  It does not hold the `:run_again` Fact either (conductor#204): a request to run a Check again lives in memory only,
  as the saved results of the Checks do, and a restart runs each Check again.

  It holds the `:blockers` Fact (conductor#122), so a restart keeps a blocked Card in Draft before the next read. The
  blockers go inside the saved Card text, under `blockers`, as the ids of the Comments do, for the same RollBack. A row
  saved before conductor#122 holds none, and `NoBlockers` passes it until that read; the GitHost Sensor sends the
  blockers before the Card's text, so the read itself never starts an Engineer on a blocked Card. It does not hold the
  `:required_checks` Fact, for the RollBack of `:epic`: the Sensor reads it on each pass, and the CI result that the
  row keeps holds the Card until then.

  It holds the ids of the `:comments` Fact only (conductor#57), not their text: a notice needs only the text of a new
  Comment, which the Sensor reads. The ids go inside the saved Card text, under `comment_ids`, not under a key of
  their own: a RollBack starts the old code on this table, which reads each key of the Card text that it knows and
  leaves the others, but cannot read a key of the row that it does not know. So after a restart no Comment that the
  Engineer heard of comes again, and a row saved before conductor#57 gives no notice for the Comments of its Card
  until the next read.

  **Bound:** one row of the `card_states` table for each open Card, and one for each Card that the Owner took off the
  Board. On Fri 2026-12-04 the table held 7 rows. After 1,000 Card runs, with 10 open Cards, it holds about 10 rows
  and the rows of the Cards off the Board, under 1 MB (guides/architecture/capacity.md).

  **Remover:** the StateKeeper deletes the row of a Card when the Card reaches Done (`StateKeeper.CardTable`). No
  remover deletes the row of a Card off the Board yet: such a Card is rare, and keeps one row of a few KB.
  """

  use Ecto.Schema

  alias Conductor.Core.CardSpec
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{card: String.t(), facts: map()}

  @primary_key {:card, :string, autogenerate: false}
  schema "card_states" do
    field :facts, :map
    timestamps(type: :utc_datetime, inserted_at: false)
  end

  @doc "The row that saves `facts` of `card`."
  @spec new(String.t(), Lifecycle.facts()) :: t()
  def new(card, facts),
    do: %__MODULE__{
      card: card,
      facts:
        facts
        |> Map.drop([
          :code_review,
          :shortcuts,
          :epic,
          :spec,
          :run_again,
          :comments,
          :required_checks,
          :blockers
        ])
        |> Map.new(&saved/1)
        |> put_comment_ids(facts[:comments])
        |> put_blockers(facts[:blockers])
    }

  # The ids of the Card's Comments go in the saved Card text, under `comment_ids` (conductor#57).
  defp put_comment_ids(%{"card" => saved} = row, %Comments{comments: comments}),
    do: %{row | "card" => Map.put(saved, "comment_ids", for(comment <- comments, do: comment.id))}

  defp put_comment_ids(row, _comments), do: row

  # The open blockers of the Card go in the saved Card text, under `blockers` (conductor#122).
  defp put_blockers(%{"card" => saved} = row, blockers) when is_list(blockers),
    do: %{
      row
      | "card" =>
          Map.put(
            saved,
            "blockers",
            for(blocker <- blockers, do: Map.take(blocker, [:card, :title, :column, :since]))
          )
    }

  defp put_blockers(row, _blockers), do: row

  @doc "The Facts that `state` saved, by kind, as the StateKeeper records them."
  @spec facts(t()) :: Lifecycle.facts()
  def facts(%__MODULE__{card: card, facts: saved}),
    do:
      saved
      |> Map.new(&read(card, &1))
      |> put_spec()
      |> put_comments(card, saved)
      |> read_blockers(saved)

  # A row saved before conductor#122 holds no `blockers`: its Card gets its `:blockers` Fact at the next read.
  defp read_blockers(facts, %{"card" => %{"blockers" => blockers}}),
    do:
      Map.put(
        facts,
        :blockers,
        for(
          blocker <- blockers,
          do: %{
            card: blocker["card"],
            title: blocker["title"],
            column: blocker["column"],
            since: blocker["since"]
          }
        )
      )

  defp read_blockers(facts, _saved), do: facts

  # A row saved before conductor#57 holds no `comment_ids`: its Card gets its `:comments` Fact at the next read.
  defp put_comments(facts, card, %{"card" => %{"comment_ids" => ids}}),
    do:
      Map.put(facts, :comments, %Comments{
        card: card,
        comments: for(id <- ids, do: %{id: id, body: nil, on: nil})
      })

  defp put_comments(facts, _card, _saved), do: facts

  defp put_spec(%{card: %Card{body: body}} = facts),
    do: Map.put(facts, :spec, CardSpec.problems(body))

  defp put_spec(facts), do: facts

  defp saved({:column, column}), do: {"column", column}

  defp saved({kind, %Card{} = card}) when kind in [:card, :approved],
    do:
      {Atom.to_string(kind),
       %{
         "body" => card.body,
         "labels" => card.labels,
         "label_ids" => card.label_ids,
         "updated_at" => card.updated_at,
         "state" => card.state
       }}

  defp saved({:pull_request, %PullRequest{} = pull_request}),
    do: {"pull_request", pull_request |> Map.from_struct() |> Map.delete(:card)}

  defp saved({:failed_commits, %FailedCommits{} = failed}),
    do: {"failed_commits", Map.from_struct(failed)}

  defp read(_card, {"column", column}), do: {:column, column}

  defp read(card, {"card", saved}), do: {:card, card_fact(card, saved)}
  defp read(card, {"approved", saved}), do: {:approved, card_fact(card, saved)}

  defp read(_card, {"failed_commits", saved}),
    do: {:failed_commits, %FailedCommits{number: saved["number"], heads: saved["heads"]}}

  defp read(card, {"pull_request", saved}) do
    {:pull_request,
     %PullRequest{
       card: card,
       number: saved["number"],
       head: saved["head"],
       ci: saved["ci"],
       merged: saved["merged"],
       # A row saved before conductor#84 holds no files.
       files: saved["files"] || [],
       # A row saved before conductor#160 holds no `unlinked`.
       unlinked: saved["unlinked"],
       # A row saved before conductor#49 holds no `behind`. The old code reads only the keys it knows of the saved pull
       # request, so a RollBack reads this row too.
       behind: saved["behind"],
       # A row saved before conductor#122 holds none of these three: each Check that reads them passes nil.
       title: saved["title"],
       mergeable: saved["mergeable"],
       ci_commit: saved["ci_commit"]
     }}
  end

  defp card_fact(card, saved),
    do: %Card{
      card: card,
      body: saved["body"],
      labels: saved["labels"],
      # A row saved before conductor#126 holds no label ids: the tool policy then refuses each label removal on an
      # Irreversible Card, until the next read of the Card.
      label_ids: saved["label_ids"] || %{},
      updated_at: saved["updated_at"],
      # A row saved before conductor#171 holds no state.
      state: saved["state"]
    }
end

defmodule Conductor.Runtime.Storage.SavedCardText do
  @moduledoc """
  The Facts that the saved row of a Card keeps inside its saved Card text, not under a key of their own: the ids of the
  `:comments` Fact (conductor#57), the `:blockers` Fact (conductor#122) and the `:required_checks` Fact (conductor#408).
  A RollBack starts the old code on the saved rows, which reads each key of the Card text that it knows and leaves the
  others, but cannot read a key of the row that it does not know. The moduledoc of the row's schema says why each Fact
  is kept. It stores nothing: the StateKeeper's helper of the row calls it.

  A row saved before conductor#57 or conductor#122 holds no comment ids or blockers, and its Card gets the Fact at the
  next read of the GitHost Sensor. A row saved before conductor#408 holds no `required_checks` key; this module writes
  the key in each new row, as nil for a Card with no such Fact. An old row of an open pull request reads as the code
  before conductor#408 read it: the required checks of its head, with none required. `RequiredChecksReported` fails an
  open pull request with no such Fact, so without it the first start after the Deploy of conductor#408 would show each
  Card in Review in Build, and start its Engineer, until the next read. That read replaces the Fact, and saves the
  key.
  """

  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Facts.RequiredChecks

  @doc "`row`, the saved Facts of a Card, with the Facts of `facts` that go inside its saved Card text."
  @spec put(map(), map()) :: map()
  def put(row, facts),
    do:
      row
      |> put_comment_ids(facts[:comments])
      |> put_blockers(facts[:blockers])
      |> put_required_checks(facts[:required_checks])

  @doc "`facts` with the Facts that `saved`, the saved Facts of `card`, keeps inside its saved Card text."
  @spec read(map(), String.t(), map()) :: map()
  def read(facts, card, saved),
    do:
      facts
      |> put_comments(card, saved)
      |> read_blockers(saved)
      |> read_required_checks(card, saved)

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

  # The required checks of the Card go in the saved Card text, under `required_checks` (conductor#408).
  defp put_required_checks(%{"card" => saved} = row, %{
         commit: commit,
         required: required,
         reported: reported
       }),
       do: %{
         row
         | "card" =>
             Map.put(saved, "required_checks", %{
               "commit" => commit,
               "required" => required,
               "reported" => reported
             })
       }

  # The key is written also for a Card with no such Fact, so a row with no key is a row saved before conductor#408.
  defp put_required_checks(%{"card" => saved} = row, nil),
    do: %{row | "card" => Map.put(saved, "required_checks", nil)}

  defp put_required_checks(row, _checks), do: row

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

  # A row saved before conductor#408 holds no `required_checks`: its Card gets the Fact at the next read.
  defp read_required_checks(facts, _card, %{"card" => %{"required_checks" => nil}}), do: facts

  defp read_required_checks(facts, card, %{"card" => %{"required_checks" => checks}}),
    do:
      Map.put(facts, :required_checks, %RequiredChecks{
        card: card,
        commit: checks["commit"],
        required: checks["required"],
        reported: checks["reported"]
      })

  # A row saved before conductor#408, of an open pull request: the required checks of its head, with none required.
  defp read_required_checks(
         %{pull_request: %{number: number, head: head, merged: false}} = facts,
         card,
         %{"card" => %{}}
       )
       when is_integer(number) and is_binary(head),
       do: Map.put(facts, :required_checks, %RequiredChecks{card: card, commit: head})

  defp read_required_checks(facts, _card, _saved), do: facts

  # A row saved before conductor#57 holds no `comment_ids`: its Card gets its `:comments` Fact at the next read.
  defp put_comments(facts, card, %{"card" => %{"comment_ids" => ids}}),
    do:
      Map.put(facts, :comments, %Comments{
        card: card,
        comments: for(id <- ids, do: %{id: id, body: nil, on: nil})
      })

  defp put_comments(facts, _card, _saved), do: facts
end

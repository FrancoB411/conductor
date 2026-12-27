defmodule Conductor.Adapters.GitHost.Gitea.TextsTest do
  # dendral/conductor#596: the Gitea module gives each Card body and comment that the TechLead or an Engineer wrote in a
  # period, by its writer mark. The first test replays a real answer of Gitea. The others run over the Gitea twin.
  # Not async: the tests on the twin name the Gitea module as the GitHost Adapter in the app's config, as
  # `GitHost.texts/2` keeps the texts of the period.
  use ExUnit.Case, async: false

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2, read: 1]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions

  @from ~U[2026-12-07 05:00:00Z]
  @to ~U[2026-12-08 05:00:00Z]
  @noon ~U[2026-12-07 17:00:00Z]

  @tech_lead "<!-- from=tech-lead -->\n"
  @engineer "\n\n<!-- from=engineer -->"

  # A recording with no token: Gitea gives only the one public repo of the org. It contains one Card and one comment,
  # and neither has a writer mark. So this test checks the three calls and the fields of each answer against the
  # recording. The tests on the twin check the texts, and `Twin.Contract` compares the twin's fields with the
  # recorded ones.
  test "Interfaces: the recorded Card and comment have no writer mark, so the Adapter gives no text" do
    with_gitea_stub("gitea_texts", fn ->
      assert Gitea.texts("2026-12-01T00:00:00Z") == {:ok, []}
    end)

    for %{"request" => %{"uri" => uri}, "response" => %{"body_json" => [item | _rest]}} <-
          read("gitea_texts")["interactions"],
        not String.ends_with?(uri, "/repos"),
        do: assert(%{"body" => _body, "created_at" => "2026-12-0" <> _day} = item)
  end

  describe "on the twin" do
    setup do
      Twin.new_org()
      BoardActions.use_git_host(Gitea)
      {:ok, card: Twin.add_card()}
    end

    defp texts do
      {:ok, texts} = GitHost.texts(@from, @to)
      texts |> Enum.map(& &1.text) |> Enum.sort()
    end

    test "Zero: an org with no text of a session gives none", %{card: card} do
      Twin.comment(card, "Ship it.", "owner", @noon)
      assert texts() == []
    end

    test "the Adapter knows the writer by a mark at the start or the end, and gives the text without it",
         %{
           card: card
         } do
      Twin.file_card("guides", @tech_lead <> "A Card.", @noon)
      Twin.comment(card, "A comment." <> @engineer, "bot", @noon)
      Twin.comment(card, "Question: why?\n\n<!-- from=engineer question -->", "bot", @noon)

      assert texts() == ["A Card.", "A comment.", "Question: why?"]
      assert {:ok, [%{at: at} | _more]} = GitHost.texts(@from, @to)
      assert at == DateTime.to_unix(@noon)
    end

    test "the Adapter leaves out a comment of Conductor, also when Conductor quotes a mark", %{
      card: card
    } do
      Twin.comment(card, "<!-- from=conductor -->\nConductor: no.", "bot", @noon)
      Twin.comment(card, "The mark `<!-- from=engineer -->` is missing.", "bot", @noon)
      Twin.comment(card, "A review.\n\n<!-- code-review verdict=pass -->", "bot", @noon)
      assert texts() == []
    end

    test "Boundaries: a text of the start of the period is in the list, and a text of its end is not",
         %{card: card} do
      for {text, at} <- [
            {"before", DateTime.add(@from, -1)},
            {"start", @from},
            {"last", DateTime.add(@to, -1)},
            {"end", @to}
          ],
          do: Twin.comment(card, text <> @engineer, "bot", at)

      assert texts() == ["last", "start"]
    end

    test "the Adapter leaves out an old text that a session edits in the period", %{card: card} do
      Twin.comment(card, "old" <> @engineer, "bot", DateTime.add(@from, -60))
      Twin.edit_comment(card, 1, "old, with an edit" <> @engineer, @noon)
      assert texts() == []
    end

    test "Many: the Adapter reads the comments of a second page too", %{card: card} do
      for n <- 1..51, do: Twin.comment(card, "#{n}" <> @engineer, "bot", @noon)
      assert length(texts()) == 51
    end

    test "Exceptions: a failed read of the comments of one repo is an error" do
      Twin.fail_repo("conductor", :repo_comments, 500)
      assert {:error, "Gitea answered 500" <> _message} = GitHost.texts(@from, @to)
    end
  end
end

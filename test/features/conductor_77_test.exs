defmodule Conductor.Features.Conductor77Test do
  # dendral/conductor#77: the GitHost Adapter adds a Card that is in no column to a Board column.
  # Each step replays answers recorded once from the real Gitea (test/cassettes/gitea_add_*.json), with no network.
  # The Engineer of conductor#77 recorded the add on conductor#91, a throwaway Card: first in no column (the add), then
  # in Draft right after the add. The Engineer took it off the Board and closed it after the recording. The Card in
  # Build is conductor#77 itself, which was in Build while its Engineer recorded it with reads only.
  # A cassette replays the first recorded answer of a request, so the Board after the add is the cassette of the Card
  # in Draft, recorded right after the add.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: each step names the Gitea module as the GitHost in the app's config
  # (Conductor.Adapters.GitHost.Gitea.Cassette.with_gitea/2).
  use Cabbage.Feature, async: false, file: "conductor-77.feature"

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2, requests: 1]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea

  @card "conductor#91"
  @card_in_build "conductor#77"

  # Scenario: A new Card goes into Draft

  defgiven ~r/^a Card that is in no column of the Board\z/, _, _ do
    {:ok, %{card: @card, cassette: "gitea_add_draft"}}
  end

  defwhen ~r/^the caller adds the Card to the column "(?<column>[^"]+)"\z/,
          %{column: column},
          %{card: card, cassette: cassette} do
    {:ok, %{added: with_gitea(cassette, fn -> GitHost.add(card, column) end)}}
  end

  defthen ~r/^the Card is in the column "(?<column>[^"]+)" of the Board\z/,
          %{column: column},
          %{added: added} do
    assert added == :ok
    assert [{"POST", uri, ""}] = posts("gitea_add_draft")

    # Draft is column 21 of the Board, project 5; 2545 is the global id of conductor#91, not its number.
    assert uri =~ ~r{/orgs/dendral/projects/5/columns/21/issues/2545\z}

    assert with_gitea("gitea_add_same_column", fn -> Gitea.column(@card) end) ==
             {:ok, column}
  end

  # Scenario: A Card in that column already

  defgiven ~r/^a Card in the column "Draft" of the Board\z/, _, _ do
    {:ok, %{card: @card, cassette: "gitea_add_same_column"}}
  end

  defthen ~r/^the GitHost Adapter sends no add call, and the Card stays in "(?<column>[^"]+)"\z/,
          %{column: column},
          %{added: added} do
    assert added == :ok
    assert posts("gitea_add_same_column") == []

    assert with_gitea("gitea_add_same_column", fn -> Gitea.column(@card) end) ==
             {:ok, column}
  end

  # Scenario: A Card in another column

  defgiven ~r/^a Card in the column "Build" of the Board\z/, _, _ do
    {:ok, %{card: @card_in_build, cassette: "gitea_add_other_column"}}
  end

  defthen ~r/^the GitHost Adapter refuses the add, and its error names the column "(?<column>[^"]+)"\z/,
          %{column: column},
          %{added: added} do
    assert added == {:error, {:on_board, column}}
    assert posts("gitea_add_other_column") == []
  end

  defp posts(cassette), do: Enum.filter(requests(cassette), &(elem(&1, 0) == "POST"))
end

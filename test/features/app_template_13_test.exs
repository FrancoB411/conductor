defmodule Conductor.Features.AppTemplate13Test do
  # app-template#13: every engineer in every app builds from the same engineering guidelines.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "app-template-13.feature"

  alias Conductor.Guidelines

  @cassette [
    cassette_dir: "test/cassettes",
    match_requests_on: [:method, :uri, :query],
    filter_request_headers: ["authorization", "x-api-key", "cookie"],
    filter_response_headers: ["set-cookie"],
    filter_sensitive_data: [{~r/token=[\w-]+/, "token=<REDACTED>"}]
  ]

  # The commit of this card's branch whose engineering-guidelines.md Gitea answered with, in
  # test/cassettes/gitea_guidelines.json: the file was not on master yet when it was recorded.
  @recorded_ref "a7d8e896a43b944a6d7582dccd700bfbf005ce9f"

  # Scenario: A new app gets the guidelines

  defgiven ~r/^any app made from the app template\z/, _, _ do
    :ok
  end

  defwhen ~r/^an engineer starts a card in it\z/, _, _ do
    {:ok, %{agents: File.read!("AGENTS.md")}}
  end

  defthen ~r/^the app has engineering-guidelines.md, and its AGENTS.md links it\z/, _, %{
    agents: agents
  } do
    assert File.regular?(Guidelines.file_name())
    assert agents =~ "[engineering-guidelines.md](engineering-guidelines.md)"
  end

  # Scenario: Every app holds the same copy

  defgiven ~r/^any product app \(each repo marked product in scripts\/repo-kinds.txt\)\z/, _, _ do
    # The app's copy equals the template's copy Gitea answered with when recorded, not today's file, which
    # later cards change (app-template#18 added section 6).
    %{"interactions" => [%{"response" => %{"body" => same}}]} =
      "test/cassettes/gitea_guidelines.json" |> File.read!() |> JSON.decode!()

    {:ok, %{same: same, drifted: same <> "One line more.\n"}}
  end

  defwhen ~r/^CI runs\z/, _, %{same: same, drifted: drifted} do
    # What `mix guidelines.check` runs in CI, against Gitea's recorded answer with the template's copy.
    ReqCassette.with_cassette("gitea_guidelines", @cassette, fn plug ->
      check = fn copy ->
        Guidelines.check_copy("dendral/bracewater-app", {:ok, copy},
          server: "http://127.0.0.1:3000",
          token: System.get_env("GITEA_TOKEN"),
          ref: @recorded_ref,
          req: [plug: plug]
        )
      end

      {:ok, %{same: check.(same), drifted: check.(drifted)}}
    end)
  end

  defthen ~r/^its engineering-guidelines.md matches the app template's, or CI fails and names the app\z/,
          _,
          %{same: same, drifted: drifted} do
    assert same == :ok

    assert drifted ==
             {:error,
              "engineering-guidelines.md of dendral/bracewater-app differs from dendral/app-template's: " <>
                "copy dendral/app-template's file into dendral/bracewater-app"}
  end

  # Scenario: The guidelines hold the approach and the problems

  defgiven ~r/^the engineering guidelines\z/, _, _ do
    {:ok, %{text: File.read!(Guidelines.file_name())}}
  end

  defwhen ~r/^an engineer reads them\z/, _, %{text: text} do
    {:ok,
     %{sections: Regex.scan(~r/^## (.+)\n/m, text, capture: :all_but_first) |> List.flatten()}}
  end

  defthen ~r/^they find the test-first approach in layers, the test levels, the fail-fast order, and a table of well-known problems with their standard fixes\z/,
          _,
          %{text: text, sections: sections} do
    # sections 1 to 5 are present; later cards add sections after them (app-template#18)
    assert Enum.take(sections, 5) == [
             "1. How we work",
             "2. Test levels",
             "3. Domain-driven design",
             "4. Known problems and their fixes",
             "5. Test data"
           ]

    # test-first, in layers: scenarios, then each part's tests, then the code
    [_, start] = String.split(text, "- **Start from the scenarios.** ", parts: 2)
    steps = start |> String.split("\n", parts: 2) |> hd() |> String.split(~r/(?<=\.) /)

    assert Enum.take(steps, -3) == [
             "Copy the card's scenarios into tests and see them fail.",
             "Write the tests for each part and see them fail.",
             "Then write the code."
           ]

    assert table_rows(text, "| Level | What it proves |") == [
             "Scenario",
             "Unit",
             "Component",
             "Property",
             "Contract",
             "Integration",
             "Visual",
             "Smoke",
             "End-to-end"
           ]

    # the ZOMBIES list, each label in order
    assert Regex.scan(~r/^\d\. (\w+)/m, section(text, "**Data states.**"),
             capture: :all_but_first
           )
           |> List.flatten() ==
             ["Zero", "One", "Many", "Boundaries", "Interfaces", "Exceptions", "Simple"]

    # the fail-fast order, each step in order
    assert Regex.scan(~r/^\d\. (.+)/m, section(text, "**Order.**"), capture: :all_but_first)
           |> List.flatten() == [
             "Format and compile warnings.",
             "Unit, component and property tests.",
             "Contract and integration tests.",
             "Visual tests.",
             "End-to-end tests."
           ]

    problems = table_rows(text, "| Problem | Standard fix |")
    assert length(problems) == 13
    assert hd(problems) == "N+1 query problem"
    assert List.last(problems) == "A duplicate library"
  end

  # The text from `start` to the next blank line before a bold or heading line.
  defp section(text, start) do
    [_, rest] = String.split(text, start, parts: 2)
    rest |> String.split(~r/\n\n(\*\*|## )/, parts: 2) |> hd()
  end

  # The first cell of each row of the table whose header line is `header`.
  defp table_rows(text, header) do
    [_, rest] = String.split(text, header <> "\n", parts: 2)

    rest
    |> String.split("\n")
    |> Enum.drop(1)
    |> Enum.take_while(&String.starts_with?(&1, "|"))
    |> Enum.map(fn row -> row |> String.split("|") |> Enum.at(1) |> String.trim() end)
  end
end

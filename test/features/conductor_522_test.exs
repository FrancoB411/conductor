defmodule Conductor.Features.Conductor522Test do
  # dendral/conductor#522: the guides and the module docs name only the parts that exist. The first scenario reads the
  # guides for the Sensor of session tokens. The second compares the ReviewToDone table of card-lifecycle.md with
  # `ReviewToDone.checks/0`. The third reads the moduledocs of ClaudeCode and CardUser on the end of a Card's work.
  # The code review proves the wording of the guides, as testing.md#the-scenarios-are-the-acceptance-tests says: this
  # test reads from a guide only part names and the Check list. The rule "A guide names only the parts that exist"
  # stays a review check: this test keeps only the parts that this Card fixed.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-522.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone

  @card_lifecycle "guides/architecture/card-lifecycle.md"

  # Scenario: The guides name the real Sensors

  defgiven ~r/^the guides at master after the merge\z/, _, _state do
    {:ok, %{guides: guides()}}
  end

  defwhen ~r/^a reader looks for the Sensor that reads session tokens\z/, _, %{guides: guides} do
    {:ok, %{hits: for({path, text} <- guides, text =~ "session_end.ex", do: path)}}
  end

  defthen ~r/^the guides name session_end.ex, and no guide names a TokenCounter\z/,
          _,
          %{guides: guides, hits: hits} do
    assert "guides/architecture/modules.md" in hits,
           "the Sensors list of modules.md does not name session_end.ex"

    for {path, text} <- guides do
      refute text =~ ~r/TokenCounter|token_counter/, "#{path} names a TokenCounter"
    end
  end

  # Scenario: The ReviewToDone table lists every Check

  defgiven ~r/^card-lifecycle.md at master after the merge\z/, _, _state do
    {:ok, %{text: File.read!(@card_lifecycle)}}
  end

  defwhen ~r/^a reader compares the ReviewToDone table with review_to_done.ex\z/, _, %{text: text} do
    code = for module <- ReviewToDone.checks(), do: module |> Module.split() |> List.last()
    {:ok, %{table: table(text, "### ReviewToDone"), code: code}}
  end

  defthen ~r/^the table lists the same 2 Checks in the same order\z/, _, %{
    table: table,
    code: code
  } do
    # NoShortcuts and CodeReviewPassed moved to BuildToReview (conductor#630), and Reversible did too
    # (conductor#652).
    assert length(code) == 2
    assert table == code, "#{@card_lifecycle}: the ReviewToDone table lists #{inspect(table)}"
  end

  # Scenario: Every text says the end of a Card deletes its user

  defgiven ~r/^the guides and the module docs at master after the merge\z/, _, _state do
    {:ok, %{modules: [ClaudeCode, CardUser]}}
  end

  defwhen ~r/^a reader looks for what happens to the Linux user when a Card's work ends\z/,
          _,
          %{modules: modules} do
    {:ok, %{docs: for(module <- modules, do: {inspect(module), moduledoc(module)})}}
  end

  defthen ~r/^each text says that Conductor deletes the user, its home and its clone, whatever the clone holds\z/,
          _,
          %{docs: docs} do
    for {name, doc} <- docs do
      refute doc =~ ~r/stays, with a warning|asks a person to push/,
             "the moduledoc of #{name} keeps a Card's user at the end of the Card's work"

      assert doc =~ "whatever the clone holds",
             "the moduledoc of #{name} does not delete the user whatever the clone holds"
    end
  end

  defp guides do
    for path <- Path.wildcard("guides/**/*.md"), do: {path, File.read!(path)}
  end

  # The Check names of the table under `heading`, in their order.
  defp table(text, heading) do
    [_, after_heading] = String.split(text, heading <> "\n", parts: 2)
    [section | _] = String.split(after_heading, "\n#", parts: 2)

    for [name] <- Regex.scan(~r/^\| \d+ \| `(\w+)` \|/m, section, capture: :all_but_first),
        do: name
  end

  defp moduledoc(module) do
    {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end
end

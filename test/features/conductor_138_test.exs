defmodule Conductor.Features.Conductor138Test do
  # dendral/conductor#138: each design rule that is not built yet has one pending stub test that names its Card
  # (test/support/pending_feature.ex). Scenario 1 reads every stub of test/features/ (test/support/pending_stubs.ex)
  # against its feature file and the guides. Scenario 2 runs the CI check, Conductor.PendingStubs.check_cards/2, on
  # one stub with a stand-in state of its Card; .gitea/workflows/pr-qa.yml runs it with the states from the Git host.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-138.feature"

  alias Conductor.Features
  alias Conductor.PendingStubs

  # Scenario: A stub points to its card, its design and its instructions

  defgiven ~r/^a card on the Known breaks list\z/, _, _ do
    stubs = PendingStubs.list()
    assert stubs != [], "test/features/ holds at least one pending stub"
    {:ok, %{by_file: Enum.group_by(stubs, & &1.file)}}
  end

  defwhen ~r/^pass 3 writes its stubs\z/, _, %{by_file: by_file} do
    scenarios =
      for {file, _} <- by_file, into: %{} do
        [_, number] = Regex.run(~r/conductor_(\d+)_test\.exs\z/, file)
        feature = Path.join(Features.dir(), "conductor-#{number}.feature")
        {file, {String.to_integer(number), Features.file_scenarios(feature)}}
      end

    {:ok, %{scenarios: scenarios}}
  end

  defthen ~r/^conductor_<n>_test\.exs has one pending test for each scenario of the card, and each test holds the card link, the guide section link and the instructions\z/,
          _,
          %{by_file: by_file, scenarios: scenarios} do
    for {file, stubs} <- by_file do
      {card, feature_scenarios} = scenarios[file]
      names = for {name, _line} <- feature_scenarios, do: name

      assert Enum.sort(Enum.map(stubs, & &1.scenario)) == Enum.sort(names),
             "#{file} stubs each scenario once"

      for stub <- stubs do
        where = "#{file}:#{stub.line}"
        assert stub.card == card, "#{where} is tagged with its card"
        assert stub.link == PendingStubs.card_link(card), "#{where} links its card"
        assert stub.guide, "#{where} links a guide section"

        assert PendingStubs.guide_section_exists?(stub.guide),
               "#{where} links a section that exists: #{stub.guide}"

        assert length(stub.instructions) >= 2, "#{where} holds instructions"
      end
    end
  end

  # Scenario: A stub never outlives its card

  defgiven ~r/^a pending test whose card is closed\z/, _, _ do
    stub = %PendingStubs{
      file: "test/features/conductor_999_test.exs",
      line: 7,
      card: 999,
      scenario: "A closed card keeps no stub",
      link: PendingStubs.card_link(999),
      guide: "guides/architecture/card-lifecycle.md#2-stages",
      instructions: ["Build: nothing.", "Prove: nothing."]
    }

    {:ok, %{stubs: [stub], state_of: fn 999 -> :closed end}}
  end

  defwhen ~r/^CI runs\z/, _, %{stubs: stubs, state_of: state_of} do
    {:ok, %{result: PendingStubs.check_cards(stubs, state_of)}}
  end

  defthen ~r/^CI fails and names the test and the closed card\z/, _, %{result: result} do
    assert {:error, message} = result
    assert message =~ "test/features/conductor_999_test.exs:7"
    assert message =~ "A closed card keeps no stub"
    assert message =~ "card 999 is closed"
  end
end

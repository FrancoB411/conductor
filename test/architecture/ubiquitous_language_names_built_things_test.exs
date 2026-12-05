defmodule Conductor.Architecture.UbiquitousLanguageNamesBuiltThingsTest do
  @moduledoc """
  The ubiquitous language names only built things (conductor#195). An agent that reads a term of an unbuilt part,
  such as `FactReader`, looks for its module, then writes it. So the list keeps about 50 terms beside the name of each
  Check and Command, which the term check (`Conductor.TermParity`) requires, and no guide uses a deleted term unless
  the list marks it `MISSING` (shared rule 5).

  The deleted standard terms (Webhook, Query, Storage, Account, Role, Scope) and the shared terms Expand and Contract
  stay out of the second test: the shared guide says a standard term needs no entry, and the shared changing-code
  guide defines Expand and Contract, so a guide may still use each one.
  """

  use ExUnit.Case, async: true

  alias Conductor.TermParity

  @owner_words ["Stop", "Delay", "Fresh Start", "Irreversible"]

  # The most terms the list keeps beside the Check and Command names: the about 50 of the design review
  # (conductor#145, Part 5), and the built parts that the guides name outside that list, such as the GitHost.
  @most_terms 66

  # Each deleted term, with the pattern that finds a guide's use of it.
  @deleted_terms [
    {"Target design", ~r/Target design/i},
    {"Gap", ~r/\bGap\b|\bgap tests?\b/},
    {"TokenSigner", ~r/TokenSigner/},
    {"RootSecretKeeper", ~r/RootSecretKeeper/},
    {"TechLeadTokenWriter", ~r/TechLeadTokenWriter/},
    {"EngineerUser", ~r/EngineerUser/},
    {"FactReader", ~r/FactReader/},
    {"Decision", ~r/\bDecisions?\b/},
    {"Telemetry", ~r/\bTelemetry\b/},
    {"TokenCounter", ~r/TokenCounter/},
    {"Helpers", ~r/\bHelpers\b/},
    {"Wake Command", ~r/Wake Command/i},
    {"Delivered", ~r/\bDelivered\b/},
    {"Waiting", ~r/\bWaiting\b/},
    {"Delayed", ~r/\bDelayed\b/},
    {"Epic", ~r/\bEpic/},
    {"Warning", ~r/\bWarnings?\b/},
    {"Update", ~r/\bUpdates?\b/},
    {"Owner approval", ~r/Owner approval/},
    {"Pull Sensor", ~r/Pull Sensor/},
    {"Push Sensor", ~r/Push Sensor/},
    {"MarkerReader", ~r/MarkerReader/},
    {"Dropped", ~r/\bDropped\b/},
    {"Next Step", ~r/Next Step/},
    {"state line", ~r/state line/i}
  ]

  defp list, do: File.read!(TermParity.guide())

  # Each term that a line `MISSING: <term> (<why>)` of the list marks.
  defp missing_terms do
    for [term] <- Regex.scan(~r/MISSING: ([^(.\n]+)/, list(), capture: :all_but_first),
        do: String.trim(term)
  end

  defp terms(text),
    do: Regex.scan(~r/\*\*([^*]+)\*\*/, text, capture: :all_but_first) |> Enum.map(&hd/1)

  test "the list keeps about 50 terms beside the Check and Command names, the Owner's words among them" do
    names = MapSet.new(TermParity.names(), fn {_module, term} -> term end)
    terms = list() |> terms() |> Enum.uniq()
    kept = Enum.reject(terms, &(&1 in names))

    assert length(kept) <= @most_terms,
           "#{TermParity.guide()} holds #{length(kept)} terms beside the Check and Command names: #{inspect(kept)}"

    for word <- @owner_words,
        do: assert(word in terms, "#{TermParity.guide()} lacks the Owner's word #{word}")
  end

  test "no guide uses a deleted term, unless the list marks it MISSING" do
    missing = MapSet.new(missing_terms())

    for path <- Path.wildcard("guides/**/*.md"),
        {term, pattern} <- @deleted_terms,
        term not in missing,
        {line, number} <- Enum.with_index(String.split(File.read!(path), "\n"), 1) do
      refute line =~ pattern,
             "#{path}:#{number} uses the deleted term #{term}: rewrite it, or mark it MISSING"
    end
  end

  test "each MISSING mark names a deleted term" do
    deleted = MapSet.new(@deleted_terms, &elem(&1, 0))

    for term <- missing_terms() do
      assert term in deleted,
             "#{TermParity.guide()} marks #{term} MISSING, but no test deletes it"
    end
  end
end

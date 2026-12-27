defmodule Conductor.Architecture.UbiquitousLanguageNamesBuiltThingsTest do
  @moduledoc """
  The ubiquitous language names only built things (conductor#195). An agent that reads a term of an unbuilt part,
  such as `FactReader`, looks for its module, then writes it. So the list keeps the about 50 terms of the design
  review (conductor#145, Part 5) beside the name of each Check and Command, which the term check
  (`Conductor.TermParity`) requires. A term of an unbuilt part leaves the list; a guide that still uses it marks it
  `MISSING` (shared rule 5), and the open Card that builds the part adds the term back.

  A guide writes a deleted standard term (webhook, query, storage, account, role, scope) in lower case, as a plain
  word, so the deleted-term test finds only its use as a term, in capitals. The shared changing-code guide defines
  Expand and Contract, so the list marks each one `MISSING` with a link to that guide, and a guide may still use it.
  """

  use ExUnit.Case, async: true

  alias Conductor.TermParity

  @owner_words ["Stop", "Delay", "Fresh Start", "Irreversible"]

  # The about 50 terms of the design review (conductor#145, Part 5, section 2, last paragraph). Part 5
  # names the Check template by its old name (conductor#54). conductor#182 removed the Now label: the Progress page
  # shows the state of each Card.
  @part_5_terms ~w(Conductor Owner TechLead Engineer API Authenticator Authorizer Sensor Adapter Command Fact Event
                   StateKeeper EventBus CommandPicker ObanUniqueJob Fingerprint Fingerprinter Card Stage Draft Build
                   Review Done Transition Walk Check Pass Fail FailedCommits Stop Cause Wait Delay Blue Green Deploy
                   Standby Lock RollBack Building Irreversible) ++
                  [
                    "Check template",
                    "Fresh Start",
                    "Stop Command",
                    "Off the Board",
                    "Time budget",
                    "To-do list"
                  ]

  # The built names that the list keeps beyond Part 5, each for its reason. Shared rule 4 keeps a word that a guide
  # uses as the name of a part.
  @kept_beyond_part_5 %{
    "OutsideWorld" => "rule 4: the guides name it 19 times",
    "GitHost" => "rule 4: the guides name the GitHost and its Sensor",
    "Board" => "rule 4: the guides name the Board and its Sensor",
    "Clock" => "rule 4: the guides name the Clock and its Sensor",
    "AI Coding Tool" => "rule 4: the guides name it 17 times",
    "Boundary" => "rule 4: a guide of that name, and its rules",
    "Score" => "rule 4: the code review gives one",
    "Threshold" => "rule 4: the code review passes at it",
    "Poller" => "the Card's plan shortens it to one sentence",
    "Start command" => "the Card's plan shortens it to one sentence",
    "MarkerReader" => "the Card's plan does not delete it",
    "Owner approval" => "the Card's plan does not delete it",
    "Engineer folder" => "the Card's plan does not delete it",
    "Card text" => "card 57 adds it: the Notices read it, and NotifyEngineer names its sections",
    "Card spec" =>
      "card 199 adds it: the Check SpecValid validates it (conductor#522 adds it back)",
    "Comment" => "card 57 adds it: the GitHost Sensor reads it as the Comments Fact",
    "Card state" => "card 57 adds it: its Story names it",
    "Input" => "card 57 adds it: NotifyEngineer tells the Engineer of each one",
    "Epic" => "card 201 adds it: Conductor closes an Epic when its Scenarios pass",
    "Epic test" => "card 201 adds it: EpicTestMatchesFeature compares it with the Epic's Feature",
    "Conductor acts" =>
      "card 492 adds it: the Stops and the status pill read a Command in flight as it",
    "Background job" => "card 492 adds it: an idle Engineer waits on it, not on a person",
    "Action log" => "card 59 adds it: ObanUniqueJob writes one entry for each run of a Command",
    "Reason" => "card 59 adds it: each entry of the Action log holds one",
    "Hand-off" =>
      "card 291 adds it: the first prompt of the TechLead names it, and RestartTechLead takes it",
    "Subagent" =>
      "card 81 adds it: the SubagentStart hook gives it the communication style guide",
    "EngineerState Sensor" => "card 121 adds it: the API hands it each hook of a session",
    "Working" => "card 121 adds it: the state of a session after a prompt",
    "Idle" => "card 121 adds it: the state of a session between turns",
    "Asking" => "card 121 adds it: the state of a session while a dialog is open",
    "Waiting" => "card 121 adds it back: an idle or asking Engineer whose Card has a Wait",
    "Delayed" => "card 121 adds it back: an idle or asking Engineer whose Card has a Delay",
    "Merge budget" => "card 94 adds it: Conductor sets it from its own merge history",
    "Punch list" => "card 94 adds it: the TechLead reads it through the API",
    "Performance measure" => "card 94 adds it: the Owner approved the measures on 2026-12-04",
    "CI round" =>
      "card 671 adds it: the measures CI rounds per Card and Minutes per CI round count them",
    "Capacity Sensor" => "card 669 adds it: it reads each capacity signal",
    "Capacity signal" =>
      "card 669 adds it: the two to-do lists name each one near or past its budget",
    "Capacity budget" => "card 669 adds it: Conductor compares each capacity signal with it",
    "CI Sensor" => "card 670 adds it: it reads the CI jobs of every repo",
    "CI catalog" => "card 670 adds it: it holds each CI job with its budget",
    "Learned budget" => "card 670 adds it: each CI job with no fixed budget gets one",
    "CapacityHours Sensor" => "card 732 adds it: it reads the machines for the section Capacity",
    "CI place" => "card 732 adds it: a chart counts the places that a job holds",
    "Failed change" => "card 671 adds it: the change failure rate counts them",
    "Owner message" => "card 94 adds it: the measure Owner messages per merged card counts them",
    "Display" => "card 182 adds it back: the Progress page is the first one",
    "Progress page" => "card 182 adds it: the Owner opens it at /progress",
    "Lane card" => "card 182 adds it: the Progress page shows one for each active Engineer",
    "Pending" =>
      "card 569 adds it: a Graph card of an open Card in Build or Review that no Engineer works on",
    "Setting" => "card 203 adds it back: the Owner saves each one through the API",
    "Engineer limit" =>
      "card 203 adds it: a Card in Build waits until fewer Engineers than it run",
    "MasterCI Sensor" => "card 777 adds it: it reads the CI result of the commits of master",
    "Second CI run" => "card 777 adds it: a Card that shares no code file with master needs none",
    "Merge queue" =>
      "card 548 adds it: only its top Card of each repo gets an update from master",
    "Build queue" => "card 575 adds it: each waiting Card shows On deck and its place in it",
    "Ender" =>
      "card 650 adds it: one function names the Actor who ends each Stop, and only that Actor hears of it",
    "Question comment" =>
      "card 650 adds it: an Engineer asks the TechLead with it, and the Card waits on the TechLead",
    "Owner step" =>
      "card 674 adds it: a red CI job that names it waits on the Owner, and its Engineer gets no Fresh Start",
    "Refusal count" =>
      "card 761 adds it: the TechLead reads the counts, and the Owner decides which rules to keep",
    "Skill" => "card 624 adds it: Conductor copies each one into every session"
  }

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
    {"Goals Sensor", ~r/Goals Sensor|sensors\/goals|\[Goals\]/},
    {"Helpers", ~r/\bHelpers\b/},
    {"Wake Command", ~r/Wake Command/i},
    {"Delivered", ~r/\bDelivered\b/},
    {"Warning", ~r/\bWarnings?\b/},
    {"Update", ~r/\bUpdates?\b/},
    {"Pull Sensor", ~r/Pull Sensor/},
    {"Push Sensor", ~r/Push Sensor/},
    {"Dropped", ~r/\bDropped\b/},
    {"Next Step", ~r/Next Step/},
    {"state line", ~r/state line/i},
    {"Sidebar", ~r/Sidebar/},
    {"Rules", ~r/\*\*Rules\b|config\/rules/},
    {"Webhook", ~r/\bWebhooks?\b/},
    {"Query", ~r/\bQuery\b|\bQueries\b/},
    {"Storage", ~r/\bStorage\b/},
    {"Account", ~r/\bAccounts?\b/},
    {"Role", ~r/\bRoles?\b/},
    {"Scope", ~r/\bScopes?\b/},
    {"Expand", ~r/\bExpand\b/},
    {"Contract", ~r/\bContract\b/}
  ]

  defp list, do: File.read!(TermParity.guide())

  defp guides do
    for path <- Path.wildcard("guides/architecture/*.md") ++ ["README.md", "ARCHITECTURE.md"],
        into: "" do
      File.read!(path)
    end
  end

  # Each term that a line `MISSING: <term> (<why>)` of the list marks.
  defp missing_terms do
    for [term] <- Regex.scan(~r/MISSING: ([^(.\n]+)/, list(), capture: :all_but_first),
        do: String.trim(term)
  end

  # A guide uses a term when one of its lines holds each word of the term, in any form: "the Owner's approval" uses
  # Owner approval.
  defp uses?(lines, term) do
    words = for word <- String.split(term), do: ~r/\b#{Regex.escape(word)}/i
    Enum.any?(lines, fn line -> Enum.all?(words, &(line =~ &1)) end)
  end

  defp terms(text),
    do: Regex.scan(~r/\*\*([^*]+)\*\*/, text, capture: :all_but_first) |> Enum.map(&hd/1)

  # The terms of the list beside the Check and Command names.
  defp kept do
    names = MapSet.new(TermParity.names(), fn {_module, term} -> term end)
    list() |> terms() |> Enum.uniq() |> Enum.reject(&(&1 in names))
  end

  # The Actors of the Boundary, Core and Runtime sections: each one names a module.
  defp module_actors do
    for section <- ["Boundary", "Core", "Runtime"],
        [_, text] <- Regex.scan(~r/### #{section}\n(.*?)(?=\n###)/s, list()),
        [term] <- Regex.scan(~r/^- \*\*([^*]+)\*\* \(Actor\)/m, text, capture: :all_but_first),
        do: term
  end

  # The last part of each module name of the app, and each folder of `lib/`, in lower case, without `_`.
  defp module_parts do
    modules =
      for path <- Path.wildcard("lib/**/*.ex"),
          [name] <- Regex.scan(~r/defmodule ([\w.]+)/, File.read!(path), capture: :all_but_first),
          do: name |> String.split(".") |> List.last()

    folders = for path <- Path.wildcard("lib/**"), File.dir?(path), do: Path.basename(path)

    MapSet.new(modules ++ folders, &(&1 |> String.replace("_", "") |> String.downcase()))
  end

  describe "Feature: The ubiquitous language names only built things" do
    test "Scenario: No term names an unbuilt part" do
      # Given the pruned list, when an agent reads each term,
      # then each term is used by a guide paragraph that describes built code, or by an open Card.
      lines = String.split(guides(), "\n")

      for term <- kept() do
        assert uses?(lines, term),
               "No guide uses the term #{term}: delete it from #{TermParity.guide()}"
      end

      parts = module_parts()

      for term <- module_actors() do
        assert String.downcase(term) in parts or (String.downcase(term) <> "s") in parts,
               "#{TermParity.guide()} names the Actor #{term}, but no module of lib/ has its name"
      end
    end

    test "Scenario: The Owner's words stay" do
      # Given the pruned list, when the Owner reads it,
      # then Stop, Delay, Fresh Start and Irreversible are in it.
      terms = terms(list())

      for word <- @owner_words,
          do: assert(word in terms, "#{TermParity.guide()} lacks the Owner's word #{word}")
    end
  end

  test "the list keeps the about 50 terms of Part 5, and each other term for its reason" do
    assert length(@part_5_terms) in 45..55

    expected = MapSet.new(@part_5_terms ++ Map.keys(@kept_beyond_part_5))
    kept = MapSet.new(kept())

    assert MapSet.difference(kept, expected) == MapSet.new(),
           "#{TermParity.guide()} keeps terms that neither Part 5 nor a reason keeps: delete them, or state the reason"

    assert MapSet.difference(expected, kept) == MapSet.new(),
           "#{TermParity.guide()} lacks terms that Part 5 or a reason keeps"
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

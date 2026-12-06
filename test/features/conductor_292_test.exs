defmodule Conductor.Features.Conductor292Test do
  # dendral/conductor#292: the Adapter that starts, tells, restarts and lists the AI sessions is the AI Session
  # Adapter (Conductor.Adapters.AISession), since it serves the TechLead and each Engineer. The steps search the files
  # of the repo for the old names. The old names are built from parts, so this file and its feature file do not
  # name them; both are left out of the search, since they name the old names to forbid them. The Card leaves out the
  # recorded Gitea answers (test/cassettes/) too: they record Card text as it was, as the decision records do.
  # The search reads the whole text of each file, so an old name split over two lines still counts.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-292.feature"

  @roots ["lib", "config", "test", "guides", "priv"]
  @files ["AGENTS.md", "README.md"]
  @own ["test/features/conductor_292_test.exs", "test/features/conductor-292.feature"]
  @cassettes "test/cassettes/"

  # The old names: the module, the words, the config keys and the test stand-in.
  @old [
    ~r/Conductor\.Adapters\.#{"Engin" <> "eer"}\b/,
    ~r/#{"Engin" <> "eer"}\s+Adapter/i,
    ~r/:#{"engin" <> "eer"}_tools\b/,
    ~r/:conductor,\s*:#{"engin" <> "eer"}\b/,
    ~r/Fake#{"Engin" <> "eer"}\b/,
    ~r/fake_#{"engin" <> "eer"}\.ex\b/
  ]

  defgiven ~r/^the code, the config, the tests, the guides, AGENTS.md, README.md and the prompts\z/,
           _,
           _ do
    files =
      (Enum.flat_map(@roots, &Path.wildcard(Path.join(&1, "**/*"))) ++ @files)
      |> Enum.filter(&File.regular?/1)
      |> Enum.reject(&(&1 in @own or String.starts_with?(&1, @cassettes)))

    assert "lib/conductor/adapters/ai_session.ex" in files
    {:ok, %{files: files}}
  end

  defwhen ~r/^the rename is done\z/, _, %{files: files} do
    hits =
      for file <- files,
          text = File.read!(file),
          String.valid?(text),
          pattern <- @old,
          [{at, length}] <- Regex.scan(pattern, text, return: :index),
          do: "#{file}:#{line_of(text, at)}: #{binary_part(text, at, length)}"

    paths = for file <- files, Enum.any?(@old, &Regex.match?(&1, file)), do: file
    {:ok, %{hits: hits ++ paths}}
  end

  defthen ~r/^none of them names Conductor.Adapters.Engineer or the Engineer Adapter\z/,
          _,
          %{hits: hits} do
    assert hits == [], "The old names remain:\n" <> Enum.join(hits, "\n")
  end

  defthen ~r/^the decision records in docs\/decisions and the recorded Gitea answers in test\/cassettes are not searched\z/,
          _,
          %{files: files} do
    refute Enum.any?(files, &String.starts_with?(&1, "docs/"))
    refute Enum.any?(files, &String.starts_with?(&1, @cassettes))
  end

  defp line_of(text, at), do: text |> binary_part(0, at) |> String.split("\n") |> length()
end

defmodule Conductor.Features.Conductor217Test do
  # dendral/conductor#217: the guides name only built modules and use the goal names of goals.md. Each step reads the
  # Markdown files of guides/, so a guide that names a Harness module again, or gets back an "Under the Hood" section or
  # the word "Velocity", fails CI.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-217.feature"

  # Scenario: No guide names a module that does not exist

  defgiven ~r/^the guides on master\z/, _, _ do
    guides = Path.wildcard("guides/**/*.md")
    assert guides != []
    {:ok, %{guides: guides}}
  end

  defwhen ~r/^the guide test runs\z/, _, %{guides: guides} do
    {:ok, %{texts: Map.new(guides, &{&1, File.read!(&1)})}}
  end

  defthen ~r/^no guide names a Harness module, no guide has an "Under the Hood" section, and no guide says "Velocity"\z/,
          _,
          %{texts: texts} do
    assert lines(texts, ~r/\bHarness(Web)?\.|mix harness\.|lib\/harness\//) == []
    assert lines(texts, ~r/under the hood/i) == []
    assert lines(texts, ~r/velocity/i) == []
  end

  # Each line that matches, as "file:line: text", so a failure names where to fix.
  defp lines(texts, pattern) do
    for {file, text} <- Enum.sort(texts),
        {line, n} <- Enum.with_index(String.split(text, "\n"), 1),
        line =~ pattern,
        do: "#{file}:#{n}: #{line}"
  end
end

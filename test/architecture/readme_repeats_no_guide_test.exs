defmodule Conductor.Architecture.ReadmeRepeatsNoGuideTest do
  # guides/README.md, "The README links, the guides explain" (conductor#389; dendral/guides communication-style-guide.md,
  # "Push Detail Down to Its Last Responsible Layer"): each rule keeps one home. The README links to a detail and never
  # repeats it. The test fails on each sentence of the README, of eight words or more, that a guide or AGENTS.md also
  # holds, and names the sentence and the file.
  use ExUnit.Case, async: true

  @min_words 8

  test "no guide and no AGENTS.md repeats a sentence of the README" do
    assert repeats(File.read!("README.md"), ["AGENTS.md" | Path.wildcard("guides/**/*.md")]) == []
  end

  @tag :tmp_dir
  test "a guide that repeats a sentence of the README is named", %{tmp_dir: dir} do
    guide = Path.join(dir, "guide.md")

    File.write!(
      guide,
      "Intro.\nConductor makes AI coding agents finish\nthe job the way you asked. More.\n"
    )

    readme =
      "# Conductor\n\nConductor makes AI coding agents finish the job the way you asked.\n\nShort one.\n"

    assert repeats(readme, [guide]) == [
             "#{guide} repeats: Conductor makes AI coding agents finish the job the way you asked."
           ]
  end

  defp repeats(readme, files) do
    for file <- files,
        text = normalize(File.read!(file)),
        sentence <- sentences(readme),
        String.contains?(text, sentence),
        do: "#{file} repeats: #{sentence}"
  end

  # The sentences of the text: each paragraph and each list item, with no heading and no Markdown marks, split at each
  # stop.
  defp sentences(text) do
    text
    |> String.replace(~r/^#.*$/m, "")
    |> String.split(~r/\n\s*\n|\n(?=\s*(-|\d+\.)\s)/)
    |> Enum.flat_map(&(&1 |> normalize() |> String.split(~r/(?<=[.!?:])\s/)))
    |> Enum.filter(&(length(String.split(&1)) >= @min_words))
  end

  defp normalize(text) do
    text
    |> String.replace(~r/^\s*(#+|-|\d+\.)\s/m, " ")
    |> String.replace(~r/[*`]/, "")
    |> String.split()
    |> Enum.join(" ")
  end
end

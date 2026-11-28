defmodule Conductor.Features.AppTemplate18Test do
  # app-template#18: every app's ARCHITECTURE.md links the messaging rules of the harness.
  # The steps check the Terms, writers and command, not exact sentences, so the wording may improve.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "app-template-18.feature"

  @terms ["Owner", "Ask", "Answer", "Ack", "Resolved", "Answer time budget"]

  defgiven ~r/^any app made from the app template\z/, _, _ do
    {:ok, %{architecture: File.read!("ARCHITECTURE.md")}}
  end

  defwhen ~r/^the owner follows the messaging link in its ARCHITECTURE.md\z/, _, %{
    architecture: architecture
  } do
    # The one link whose anchor names messaging, as a reader clicks it: file, then heading.
    [[file, anchor]] =
      Regex.scan(~r/\]\(([\w.-]+\.md)#([\w-]*messaging[\w-]*)\)/, architecture,
        capture: :all_but_first
      )

    {:ok, %{section: section(File.read!(file), anchor)}}
  end

  defthen ~r/^the rule says each question has four messages, ask, answer, ack and resolved, each with one writer\z/,
          _,
          %{section: section} do
    assert table_rows(section, "| Term | Meaning |") |> Enum.map(&hd/1) == @terms

    writers = table_rows(section, "| Message | Writer |")
    # four messages, in order, each with one writer
    assert Enum.map(writers, &hd/1) == ["Ask", "Answer", "Ack", "Resolved"]
    assert Enum.all?(writers, &(length(&1) == 2))

    writer = Map.new(writers, fn [message, who] -> {message, who} end)
    assert writer["Ask"] =~ "asker"
    assert writer["Answer"] =~ "answers"
    refute writer["Answer"] =~ "asker"
    assert writer["Ack"] =~ "asker"
    assert writer["Resolved"] =~ "asker"
  end

  defthen ~r/^the rule says every escalation to the owner is one message_owner command, and names the answer time budget as an example setting\z/,
          _,
          %{section: section} do
    assert Regex.match?(~r/^\d\. .*escalation to the owner.*`message_owner`/m, section)

    [budget] =
      section
      |> table_rows("| Term | Meaning |")
      |> Enum.filter(&(hd(&1) == "Answer time budget"))

    meaning = Enum.at(budget, 1)
    assert meaning =~ "setting"
    assert meaning =~ "for example"
  end

  # The text under the `## ` heading whose anchor is `anchor`, up to the next `## ` heading.
  defp section(text, anchor) do
    [body] =
      for part <- String.split(text, ~r/^## /m),
          [heading | _] = String.split(part, "\n", parts: 2),
          slug(heading) == anchor,
          do: part

    body
  end

  # The anchor Gitea and GitHub give a heading.
  defp slug(heading) do
    heading |> String.downcase() |> String.replace(~r/[^\w\s-]/u, "") |> String.replace(" ", "-")
  end

  # The cells of each row of the table whose header line is `header`.
  defp table_rows(text, header) do
    [_, rest] = String.split(text, header <> "\n", parts: 2)

    rest
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.drop(1)
    |> Enum.take_while(&String.starts_with?(&1, "|"))
    |> Enum.map(fn row ->
      row |> String.split("|") |> Enum.slice(1..-2//1) |> Enum.map(&String.trim/1)
    end)
  end
end

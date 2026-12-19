defmodule Conductor.Features.Conductor529Test do
  # dendral/conductor#529: each section of Conductor's guides whose principle a diff can break ends with a review
  # mark, and a rule that a build check keeps names that check instead. The steps read the guides of this commit, as
  # the ReviewCode Command reads them at master after the merge, and give them to `Checklist`, a pure function of
  # them. The Command reads the Card's repo with the prefix `guides/`, so the key of a row holds it too.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-529.feature"

  alias Conductor.Core.CodeReview.Checklist
  alias Conductor.Test.CardText

  # The guides of the Card's repo, as `Conductor.Core.CodeReview.guides/1` keeps them from the archive.
  defp guides, do: for(path <- Path.wildcard("guides/**/*.md"), do: {path, File.read!(path)})

  defp rule_keys(items), do: for(%{key: "RULE " <> _rest = key} <- items, do: key)

  defgiven ~r/^a pull request that keeps a Card's Stage in a process field\z/, _, _ do
    {:ok, %{guides: guides()}}
  end

  defgiven ~r/^a pull request that changes guides\/architecture\/modules.md\z/, _, _ do
    {:ok, %{guides: guides()}}
  end

  defwhen ~r/^Conductor (?:reviews the pull request|builds the checklist)\z/, _, %{guides: guides} do
    {:ok, %{items: Checklist.items(CardText.valid(), Checklist.rules(guides))}}
  end

  defthen ~r/^the checklist holds the row "RULE (?<anchor>[^"]+)"\z/, %{anchor: anchor}, %{
    items: items
  } do
    key = "RULE guides/" <> anchor
    assert [%{text: text}] = Enum.filter(items, &(&1.key == key)), inspect(rule_keys(items))
    assert text =~ "never stores a separate copy of a Card's Stage"
    assert text =~ "(checked by review:"
  end

  defthen ~r/^no row comes from the section of Conductor.Runtime\z/, _, %{items: items} do
    refute "RULE guides/architecture/modules.md#6-conductorruntime-libconductorruntime" in rule_keys(
             items
           )

    refute Enum.any?(
             items,
             &(&1.text =~ "Each query of the API takes the scope of its caller first")
           )
  end
end

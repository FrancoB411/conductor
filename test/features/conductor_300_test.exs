defmodule Conductor.Features.Conductor300Test do
  # dendral/conductor#300: the RULE rows of the code review's checklist are the guide sections that hold a line
  # `(checked by review: ...)`, in dendral/guides and in the Card's own repo, and no fixed list. The steps give the
  # guide texts to `Checklist` (a pure function of them), as the ReviewCode Command does after it reads the guides at
  # master.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-300.feature"

  alias Conductor.Core.CodeReview.Checklist

  @spec_text """
  ### Success Criteria
  - The report names the Card. Test: unit
  """

  @by_review """
  # Reports

  ## Each Report Names Its Card

  A report names its Card in its first line.

  (checked by review: the review reads it)

  ## Other Notes
  """

  @not_kept """
  # Notes

  ## A Plain Section

  A note that no check keeps.
  """

  defgiven ~r/^a guide section of dendral\/guides that holds a line "\(checked by review: the review reads it\)"\z/,
           _,
           _ do
    {:ok,
     %{guides: [{"reports.md", @by_review}], key: "RULE reports.md#each-report-names-its-card"}}
  end

  defgiven ~r/^a guide section with no checked by review line\z/, _, _ do
    {:ok, %{guides: [{"notes.md", @not_kept}]}}
  end

  defwhen ~r/^Conductor reviews a Card's pull request\z/, _, %{guides: guides} do
    {:ok, %{items: Checklist.items(@spec_text, Checklist.rules(guides))}}
  end

  defthen ~r/^the checklist has a RULE row for that section, with its text\z/, _, %{
    items: items,
    key: key
  } do
    assert [%{key: ^key, text: text}] = Enum.filter(items, &String.starts_with?(&1.key, "RULE "))
    assert text =~ "A report names its Card in its first line."
    assert text =~ "(checked by review: the review reads it)"
    refute text =~ "Other Notes"
  end

  defthen ~r/^the checklist has no RULE row for that section\z/, _, %{items: items} do
    assert Enum.filter(items, &String.starts_with?(&1.key, "RULE ")) == []
    assert [%{key: "DOD 1"}] = items
  end
end

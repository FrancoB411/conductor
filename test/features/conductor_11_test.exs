defmodule Conductor.Features.Conductor11Test do
  # dendral/conductor#11: one guide defines the tool policy of the TechLead and the Engineer, and the Owner's override
  # (guides/architecture/tool-policy.md, docs/decisions/0020-tool-policy.md).
  # A design Card: each step reads a file. The steps check the headings and the terms each part must name, not the
  # wording, so the text may improve.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-11.feature"

  @guide "guides/architecture/tool-policy.md"

  defgiven ~r/^the conductor repo after this card\z/, _, _ do
    assert File.regular?("mix.exs")
    :ok
  end

  defwhen ~r/^a reader opens guides\/architecture\/tool-policy.md\z/, _, _ do
    assert File.regular?(@guide)
    {:ok, %{sections: sections(File.read!(@guide))}}
  end

  defwhen ~r/^a reader opens docs\/decisions\/\z/, _, _ do
    {:ok, %{records: Path.wildcard("docs/decisions/[0-9][0-9][0-9][0-9]-*.md")}}
  end

  # Scenario: The guide defines the tool policy

  defthen ~r/^it says that a refused command is a rule of the Authorizer policy for the TechLead or the Engineer Role, that each rule names the tool that replaces the command and a one-line redirect, how the AI Coding Tool adapter turns the policy into the tool's settings and hook, and what the hook sends to Conductor\z/,
          _,
          %{sections: sections} do
    rule = Map.fetch!(sections, "The Rule")
    assert rule =~ "Authorizer"
    assert rule =~ "TechLead"
    assert rule =~ "Engineer"
    assert rule =~ "`use`"

    adapter = Map.fetch!(sections, "The Adapter")
    assert adapter =~ "ClaudeCode"
    assert adapter =~ "settings"
    assert adapter =~ "hook"

    hook = Map.fetch!(sections, "The Hook")
    assert hook =~ "API"
    assert hook =~ "token"
    assert hook =~ "Authenticator"

    # Section 2 of the security guide links the new guide.
    [_, section_2] =
      String.split(File.read!("guides/architecture/security-and-policy.md"), "## 2. ", parts: 2)

    [section_2 | _] = String.split(section_2, "\n## ", parts: 2)
    assert section_2 =~ "(tool-policy.md)"
    :ok
  end

  # Scenario: The guide defines the Owner's override

  defthen ~r/^it says how the Owner grants an override in text, what one grant covers, when it ends, and where Conductor records it\z/,
          _,
          %{sections: sections} do
    override = Map.fetch!(sections, "The Owner's Override")
    assert override =~ "Owner"
    assert override =~ "account"
    assert override =~ "ends"
    assert override =~ "Fact"
    assert override =~ "StateKeeper"
    :ok
  end

  # Scenario: The decision is recorded

  defthen ~r/^one record says why the tool policy and its override are part of the Authorizer policy, with the alternatives it weighed\z/,
          _,
          %{records: records} do
    records =
      for file <- records,
          text = File.read!(file),
          text =~ ~r/tool policy/i and text =~ ~r/override/i,
          do: text

    assert [record] = records
    assert record =~ "## Context"
    assert record =~ "## Decision"
    assert record =~ "## Alternatives"
    assert record =~ "Authorizer"
    :ok
  end

  # The text under each `## N. Heading` of the guide, keyed by the heading without its number.
  defp sections(text) do
    for part <- tl(String.split(text, ~r/^## \d+\. /m)),
        [heading, body] = String.split(part, "\n", parts: 2),
        into: %{},
        do: {heading, body}
  end
end

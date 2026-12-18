defmodule Conductor.Test.CardText do
  @moduledoc """
  The text of a test Card that passes the rules of `Conductor.Core.CardSpec` (conductor#199): each required section of
  the card-writing guide, an Audit with a `Reuse:` line (conductor#500), and a Story that parses. The test GitHost and the Gitea twin give it to each new Card, so a
  test Card in Build passes `SpecValid` unless the test writes a broken text.
  """

  # Its own top-level boundary: the test GitHosts and the tests call it.
  use Conductor.Boundaries.Declare, top_level?: true, deps: [{Conductor, :compile}], exports: []

  @story """
  Feature: A test Card
    As the Owner
    So that a test has a Card to build
    I want a Card that passes the rules

    Scenario: The Card builds
      Given a Card in Build
      When its Engineer works
      Then its pull request opens
  """

  @doc """
  The text of a Card that passes the rules. The option `story` gives the text of its gherkin block, the option `put`
  gives the text of other sections by heading, such as `%{"Out of Scope" => "- Nothing."}`, and the
  option `drop` names a section heading to leave out, such as `"Why It Matters"`.
  """
  @spec valid(keyword()) :: String.t()
  def valid(opts \\ []) do
    sections = [
      {"Now We Can", "The Owner can test a Card."},
      {"Why It Matters", "A test needs a Card."},
      {"Story", "```gherkin\n" <> Keyword.get(opts, :story, @story) <> "```"},
      {"Success Criteria", "- Given a Card, when it builds, then its test passes."},
      {"Audit",
       "- **Reuse:** None: the plan adds no new module, table, Command, Check, Cause or Stage."},
      {"Enforced Rules", "None."},
      {"Implementation Plan", "- `test/support/card_text.ex`"},
      {"Out of Scope", "- Nothing."}
    ]

    drop = Keyword.get(opts, :drop)
    put = Keyword.get(opts, :put, %{})

    for {heading, text} <- sections, heading != drop, into: "" do
      "### #{heading}\n#{Map.get(put, heading, text)}\n\n"
    end
  end
end

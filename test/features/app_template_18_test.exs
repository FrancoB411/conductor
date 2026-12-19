defmodule Conductor.Features.AppTemplate18Test do
  # app-template#18: every app's ARCHITECTURE.md links the messaging rules of the harness.
  # conductor#55: the rules live in dendral/guides (how-we-work.md, section 6), and Conductor keeps no copy. The steps
  # check that ARCHITECTURE.md links that section; scripts/test-guides.sh of dendral/guides checks the Terms, the
  # writers and the command, on each pull request there.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "app-template-18.feature"

  @messaging "https://git.dendral.net/dendral/guides/src/branch/master/how-we-work.md#6-messaging"

  defgiven ~r/^any app made from the app template\z/, _, _ do
    {:ok, %{architecture: File.read!("ARCHITECTURE.md")}}
  end

  defwhen ~r/^the owner follows the messaging link in its ARCHITECTURE.md\z/, _, %{
    architecture: architecture
  } do
    # The one link whose anchor names messaging, as a reader clicks it.
    [[link]] =
      Regex.scan(~r/\]\(([^)\s]+#[\w-]*messaging[\w-]*)\)/, architecture, capture: :all_but_first)

    {:ok, %{link: link}}
  end

  defthen ~r/^the rule says each question has four messages, ask, answer, ack and resolved, each with one writer\z/,
          _,
          %{link: link} do
    assert link == @messaging
  end

  defthen ~r/^the rule says every escalation to the owner is one message_owner command, and names the answer time budget as an example setting\z/,
          _,
          %{link: link} do
    assert link == @messaging
  end
end

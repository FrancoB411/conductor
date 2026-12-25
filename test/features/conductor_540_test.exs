defmodule Conductor.Features.Conductor540Test do
  # dendral/conductor#540: the `sentence-length` rule of the Stop hook. A TechLead reply has no prose sentence of more
  # than 25 words, so the Owner reads it fast. Code blocks, table rows and links are no prose, so they never count.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-540.feature"

  alias Conductor.Core.ReplyScan

  # 30 words in one sentence.
  @long "The scan reads each line of the reply and counts the words of each sentence " <>
          "so that the Owner reads a short reply fast and sees each wrong design early."

  defgiven ~r/^a TechLead reply with a prose sentence of 30 words\z/, _, _ do
    {:ok, %{reply: "The scan is ready. " <> @long <> " Nothing waits on you."}}
  end

  defgiven ~r/^a TechLead reply whose only long lines are in a code block, a table or a link\z/,
           _,
           _ do
    long = String.trim_trailing(@long, ".")

    {:ok,
     %{
       reply:
         "The scan is ready.\n\n```\n#{long}\n```\n\n| Step | What it does |\n| --- | --- |\n" <>
           "| 1 | #{long} |\n\nRead [#{long}](https://git.dendral.net/dendral/conductor/issues/540) next."
     }}
  end

  defwhen ~r/^the Stop hook scans the reply\z/, _, %{reply: reply} do
    {:ok, %{found: ReplyScan.stop(reply, :tech_lead, ["/home/s"], [])}}
  end

  defthen ~r/^the scan refuses it and quotes the start of the long sentence\z/, _, %{
    found: found
  } do
    assert found.reason =~ "- sentence-length: "
    assert found.reason =~ ~s(Found: "The scan reads each line of the reply)
  end

  defthen ~r/^the scan passes\z/, _, %{found: found} do
    assert found == nil
  end
end

defmodule Conductor.Features.Conductor786Test do
  # dendral/conductor#786: the `data-acts` rule of the Stop hook. Code and people act; data contains, is or has. Each
  # step sends the hook as the hook script does, through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-786.feature"

  import Conductor.Test.APIRequests, only: [hook: 3, sessions: 0]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, sessions()}
  end

  defgiven ~r/^a reply of the TechLead with the sentence "(?<sentence>[^"]+)"\z/,
           %{sentence: sentence},
           _ do
    {:ok, %{reply: "The check is done. " <> sentence}}
  end

  defwhen ~r/^the TechLead ends its turn\z/, _, %{tech_lead: tech_lead, reply: reply} do
    {:ok, %{answer: hook(tech_lead, "stop", %{"last_assistant_message" => reply})}}
  end

  defthen ~r/^the Stop hook refuses the reply\z/, _, %{answer: answer} do
    assert answer["decision"] == "block"
    :ok
  end

  defthen ~r/^the reason names "(?<words>[^"]+)" and the rule: code and people act, data contains, is or has\z/,
          %{words: words},
          %{answer: %{"reason" => reason}} do
    assert reason =~ "- data-acts: "
    assert reason =~ "Code and people act. Data contains, is or has."
    assert reason =~ ~s(Found: "#{words}")
    :ok
  end

  defthen ~r/^the Stop hook accepts the reply\z/, _, %{answer: answer} do
    assert answer == %{"checked" => true}
    :ok
  end
end

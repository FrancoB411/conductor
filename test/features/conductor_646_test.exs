defmodule Conductor.Features.Conductor646Test do
  # dendral/conductor#646: the first prompt of an Engineer says when to push and who merges master. Before it, no
  # prompt said so: an Engineer pushed again before a result came back, or merged master by hand, and each push ran
  # PR QA once more. The test reads the first prompt as Conductor builds it (`AISession.first_prompt/1`). The test
  # keeps the rule of each sentence; the code review keeps the words.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-646.feature"

  alias Conductor.Adapters.AISession

  @card "conductor#7"

  # Scenario: The first prompt names when to push
  # Scenario: The first prompt leaves master to Conductor

  defgiven ~r/^Conductor starts the Engineer of a Card\z/, _, _ctx do
    {:ok, %{card: @card}}
  end

  defwhen ~r/^the Engineer reads its first prompt\z/, _, %{card: card} do
    {:ok, %{prompt: AISession.first_prompt(card)}}
  end

  defthen ~r/^the prompt says to run make precommit and push once per round, after the work of that round is done\z/,
          _,
          %{prompt: prompt} do
    assert prompt =~
             "Push once per round: finish the work of the round, run `make precommit`, then push."

    assert prompt =~ "A round ends at a code review or a CI result."
    :ok
  end

  defthen ~r/^the prompt says that Conductor updates the branch from master, and that the Engineer merges master only after a merge conflict prompt\z/,
          _,
          %{prompt: prompt} do
    assert prompt =~ "Conductor updates your branch from master in its turn."
    assert prompt =~ "Merge master yourself only when a merge conflict prompt asks you to."

    # The merge conflict prompt exists, and it is the prompt that tells the Engineer to merge master.
    assert File.read!("priv/prompts/engineer/merge_conflict.md") =~
             "merge master into your branch"

    :ok
  end
end

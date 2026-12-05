defmodule Conductor.Architecture.ReviewToDoneRepeatsNoBuildToReviewStepTest do
  @moduledoc """
  ReviewToDone lists only the CheckSteps that are new in Review (conductor#193). The Walk stops at the first Fail, so a
  Card in Review passed every CheckStep of BuildToReview already. A copy of one of them in ReviewToDone is a second
  place for one rule, and the two copies drift.
  """

  use ExUnit.Case, async: true

  @guide "guides/architecture/card-lifecycle.md"

  test "no CheckStep name is in both the BuildToReview table and the ReviewToDone table" do
    guide = File.read!(@guide)
    build_to_review = check_steps(guide, "BuildToReview")
    review_to_done = check_steps(guide, "ReviewToDone")

    assert build_to_review != [] and review_to_done != []

    assert review_to_done -- build_to_review == review_to_done,
           "ReviewToDone repeats #{inspect(review_to_done -- (review_to_done -- build_to_review))}"
  end

  test "the Mermaid graph of ReviewToDone holds the same CheckSteps as its table" do
    guide = File.read!(@guide)
    [_, graph] = Regex.run(~r/subgraph RTD\[ReviewToDone\](.*?)\n  end/s, guide)
    nodes = Regex.scan(~r/^\s+\w+\[(\w+)\]$/m, graph, capture: :all_but_first) |> List.flatten()

    assert nodes == check_steps(guide, "ReviewToDone")
  end

  # The CheckStep names of the table under the `### <transition>` heading, in order.
  defp check_steps(guide, transition) do
    [_, section] = Regex.run(~r/^### #{transition}\n(.*?)(?=^### )/ms, guide)

    ~r/^\| \d+ \| `(\w+)` \|/m
    |> Regex.scan(section, capture: :all_but_first)
    |> List.flatten()
  end
end

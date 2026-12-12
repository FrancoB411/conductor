defmodule Conductor.Features.Conductor454Test do
  # dendral/conductor#454: the Reason of report_delay says why in words. The Delay comment starts with the hidden
  # marker line of Conductor's comments, and `Conductor.Core.Reasons` skips that marker.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-454.feature"

  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Reasons

  defgiven ~r/^Conductor's Delay comment on (?<card>\S+) is "(?<comment>.+)"\z/,
           %{card: card, comment: comment},
           _state do
    comment = String.replace(comment, "\\n", "\n")
    {:ok, %{event: %StopChanged{card: card, stop: 1, change: :delayed, comment: comment}}}
  end

  defwhen ~r/^the Action log writes the Reason of report_delay\z/, _, %{event: event} do
    {:ok, %{reason: Reasons.of(%{command: :report_delay, card: event.card}, event)}}
  end

  defthen ~r/^the Reason is "(?<reason>.+)"\z/, %{reason: expected}, %{reason: reason} do
    assert reason == expected
  end
end

defmodule Storybook.Screen.StatusPill do
  # The status pill of the Engineers panel (conductor#453): one pill per state of the status table of the approved
  # mockup (test/visual/designs/progress-lanes.html), in its order. Each pill has the same width and left-aligned text;
  # its color says its kind: moving, waiting on a machine, waiting on a person, something broke, not running.
  #
  # The transition of conductor#492, as the approved mockup of 2026-12-16 shows it
  # (https://claude.ai/artifact/XLh5SnLesmCwymQNU2TqPP): `in_transition` is the folded dot while Conductor acts,
  # `arriving` the pill that extends with the word of the new state, and `broke_after_transition` a failed transition,
  # which arrives at a Broke state with no color of its own. The visual test stops each animation at its end, so the
  # picture shows the end of each shape.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LaneComponents.status_pill/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  # `each_state`: each state, extended, in the order of the mockup's table: the same width, the dot at the center of
  # the round left end. Then the three shapes of the transition (conductor#492).
  def variations do
    [%VariationGroup{id: :each_state, variations: each_state()} | transition()]
  end

  defp each_state do
    [
      %Variation{id: :working, attributes: pill(:working)},
      %Variation{id: :ci_running, attributes: pill("ci-running")},
      %Variation{id: :merge_not_run, attributes: pill("merge-not-run")},
      %Variation{id: :engineer_waiting, attributes: pill("engineer-waiting")},
      %Variation{id: :owner_decision, attributes: pill("owner-decision")},
      %Variation{id: :blocked, attributes: pill("blocked")},
      %Variation{id: :pull_request_unlinked, attributes: pill("pull-request-unlinked")},
      %Variation{id: :not_acknowledged, attributes: pill("not-acknowledged")},
      %Variation{id: :ci_failed, attributes: pill("ci-failed")},
      %Variation{id: :guard_refused, attributes: pill("guard-refused")},
      %Variation{id: :spec_invalid, attributes: pill("spec-invalid")},
      %Variation{id: :asking, attributes: pill(:asking)},
      %Variation{id: :idle, attributes: pill(:idle)},
      %Variation{id: :logged_out, attributes: pill("logged-out")},
      %Variation{id: :conductor_error, attributes: pill("conductor-error")},
      %Variation{id: :no_reason, attributes: pill("no-reason")},
      %Variation{id: :session_not_ended, attributes: pill("session-not-ended")},
      %Variation{id: :draft, attributes: pill(:draft)},
      %Variation{id: :done, attributes: pill(:done)}
    ]
  end

  # Conductor acts: a dot that pulses in the accent color; the new state arrives and the pill extends with its word;
  # a failed transition arrives at a Broke state.
  defp transition do
    [
      %Variation{id: :in_transition, attributes: Map.put(pill(:working), :acting, true)},
      %Variation{id: :arriving, attributes: Map.put(pill("ci-running"), :acting, false)},
      %Variation{
        id: :broke_after_transition,
        attributes: Map.put(pill("conductor-error"), :acting, false)
      }
    ]
  end

  defp pill(state) do
    {word, kind} = Conductor.Core.Stops.pill(state)
    %{word: word, kind: kind}
  end
end

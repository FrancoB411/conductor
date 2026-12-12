defmodule Storybook.Screen.StatusPill do
  # The status pill of the Engineers panel (conductor#453): one pill per state of the status table of the approved
  # mockup (test/visual/designs/progress-lanes.html), in its order. Each pill has the same width and left-aligned text;
  # its color says its kind: moving, waiting on a machine, waiting on a person, something broke, not running.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LaneComponents.status_pill/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :working, attributes: pill(:working)},
      %Variation{id: :ci_running, attributes: pill("ci-running")},
      %Variation{id: :merge_not_run, attributes: pill("merge-not-run")},
      %Variation{id: :engineer_waiting, attributes: pill("engineer-waiting")},
      %Variation{id: :owner_decision, attributes: pill("owner-decision")},
      %Variation{id: :blocked, attributes: pill("blocked")},
      %Variation{id: :pull_request_unlinked, attributes: pill("pull-request-unlinked")},
      %Variation{id: :not_acknowledged, attributes: pill("not-acknowledged")}
    ] ++ broke_and_stopped()
  end

  defp broke_and_stopped do
    [
      %Variation{id: :ci_failed, attributes: pill("ci-failed")},
      %Variation{id: :guard_refused, attributes: pill("guard-refused")},
      %Variation{id: :spec_invalid, attributes: pill("spec-invalid")},
      %Variation{id: :asking, attributes: pill(:asking)},
      %Variation{id: :idle, attributes: pill(:idle)},
      %Variation{id: :logged_out, attributes: pill(:logged_out)},
      %Variation{id: :conductor_error, attributes: pill("conductor-error")},
      %Variation{id: :no_reason, attributes: pill("no-reason")},
      %Variation{id: :session_not_ended, attributes: pill("session-not-ended")},
      %Variation{id: :draft, attributes: pill(:draft)},
      %Variation{id: :done, attributes: pill(:done)}
    ]
  end

  defp pill(state) do
    {word, kind} = Conductor.Core.Stops.pill(state)
    %{word: word, kind: kind}
  end
end

defmodule Conductor.Features.Conductor662Test do
  # dendral/conductor#662: each milestone row of the Progress page shows its name and count on line 1, and its bar at
  # full width on line 2, so every bar starts and ends at the same x. The scenarios save the story pages and run the
  # real browser test of the row (test/visual/milestone_bars.spec.mjs) on the story page of the Milestones panel
  # (`ConductorWeb.LaneComponents.milestones_panel/1`, the panel that `ConductorWeb.ProgressLive` draws), at 1440 px
  # and at 390 px. Each Then step asserts on the one browser test of its panel and width.
  # Tagged e2e: it needs the shell of flake.nix and `npm ci` in test/visual, as the end-to-end step of CI gives it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-662.feature"

  alias Conductor.StoryPages

  @moduletag :e2e
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  @visual Path.expand("../visual", __DIR__)
  @line_test "each row shows the name and count on line 1 and its bar at full width on line 2"

  setup_all do
    # The story pages load the app's stylesheet, which `mix tailwind conductor` builds into priv/static.
    Mix.Task.rerun("tailwind", ["conductor"])
    %{pages: pages} = StoryPages.save()

    assert Enum.any?(pages, &(&1.file == "milestones_panel.html")),
           "the Storybook saved the Milestones panel"

    :ok
  end

  # Scenario: The Milestones panel

  defgiven ~r/^the Progress page shows three open milestones\z/, _, _ do
    {:ok, %{panel: "Milestones panel", width: 1440}}
  end

  defwhen ~r/^the Owner reads the Milestones panel\z/, _, state do
    {:ok, %{run: run(state)}}
  end

  defthen ~r/^each row shows the name on the left and the count on the right on line 1\z/,
          _,
          state do
    passed!(state)
  end

  defthen ~r/^each row shows its bar on line 2, from the start of the name to the right edge\z/,
          _,
          state do
    passed!(state)
  end

  defthen ~r/^every bar starts and ends at the same x\z/, _, state do
    passed!(state)
  end

  # Scenario: The Shipped panel

  defgiven ~r/^a milestone that shipped\z/, _, _ do
    {:ok, %{panel: "Shipped panel", width: 1440}}
  end

  defwhen ~r/^the Owner reads the Shipped panel\z/, _, state do
    {:ok, %{run: run(state)}}
  end

  defthen ~r/^line 1 shows the name, the count and the close date\z/, _, state do
    passed!(state)
  end

  defthen ~r/^line 2 shows the bar at full width\z/, _, state do
    passed!(state)
  end

  # Scenario: Phone width

  defgiven ~r/^a screen 390 px wide\z/, _, _ do
    {:ok, %{width: 390}}
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, state do
    {:ok, %{run: run(state)}}
  end

  defthen ~r/^each row keeps the same two lines\z/, _, state do
    # Both panels at 390 px: the test of each panel checks the two lines of each row.
    passed!(state, 2)
  end

  # Runs the browser test of the row at the width of the state, for one panel or, with no panel, for both.
  defp run(state) do
    grep = if state[:panel], do: ["--grep", "#{state.panel}: #{@line_test}"], else: []

    System.cmd(
      "npx",
      ["playwright", "test", "milestone_bars.spec.mjs", "--project=milestone-bars-#{state.width}"] ++
        grep,
      cd: @visual,
      stderr_to_stdout: true
    )
  end

  defp passed!(%{run: {out, code}}, count \\ 1) do
    assert code == 0, out
    assert out =~ "#{count} passed", out
  end
end

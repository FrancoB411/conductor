defmodule Conductor.Features.Conductor698Test do
  # dendral/conductor#698: the browser keeps the side menu open or closed as the Owner left it on a wide screen. Only a
  # real browser keeps localStorage and shows the first paint, so each scenario is tagged e2e (`mix test --only e2e`,
  # the job e2e of CI). A Given step starts Conductor on a free port (Conductor.MenuBrowser); each Then step runs the
  # test of test/visual/side_menu.spec.mjs that holds its scenario. That test closes, opens and reloads the menu
  # itself, so a When step only names the act.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the browser's LiveView processes share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-698.feature"

  alias Conductor.MenuBrowser

  # The browser steps build the assets and run Playwright, so a step may take more than ExUnit's 60 s. A tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The Owner closes the menu and reloads

  defgiven ~r/^the Progress page at 1440 px with its side menu open\z/, _, _ do
    serve(["a closed side menu stays closed after a reload"])
  end

  defwhen(~r/^the Owner closes the side menu and reloads the page\z/, _, _, do: :ok)

  defthen ~r/^the menu does not slide or flash during the load\z/, _, state do
    browser(state, "a closed side menu loads with no slide and no flash")
  end

  # Scenario: The choice holds on another page

  defgiven ~r/^the Owner closed the side menu on the Progress page\z/, _, _ do
    serve(["a closed side menu stays closed on another page"])
  end

  defwhen(~r/^the Owner opens the Controls page at 1440 px\z/, _, _, do: :ok)

  # Scenario: The Owner opens the menu again

  defgiven ~r/^a side menu that the Owner closed\z/, _, _ do
    serve([
      "a side menu opened again stays open after a reload",
      "an update of the page keeps the side menu as the Owner left it",
      "a big card opens its page with the side menu open"
    ])
  end

  defwhen(~r/^the Owner opens it and reloads the page\z/, _, _, do: :ok)

  defthen ~r/^the page loads with its side menu open\z/, _, state do
    browser(state)
  end

  # Scenario: A phone still loads with a closed menu. The browser test makes the window 390 px wide itself, as one
  # browser holds the choice of the wide screen.

  defgiven ~r/^the Owner left the side menu open at 1440 px\z/, _, _ do
    serve([
      "a phone loads with a closed side menu",
      "a press on a phone or on the start page saves no choice"
    ])
  end

  defwhen(~r/^the Progress page loads at 390 px\z/, _, _, do: :ok)

  # Scenario: The browser refuses the storage

  defgiven ~r/^a browser that refuses localStorage\z/, _, _ do
    serve(["the side menu loads open when the browser refuses the storage"])
  end

  defwhen(~r/^the Progress page loads at 1440 px\z/, _, _, do: :ok)

  defthen ~r/^the page loads with its side menu open, as today\z/, _, state do
    browser(state)
  end

  # Scenarios 1, 2 and 4

  defthen ~r/^the page loads with its side menu closed\z/, _, state do
    browser(state)
  end

  # Starts Conductor, and names the browser tests that prove the first Then step of the scenario.
  defp serve(tests), do: {:ok, %{url: MenuBrowser.serve(), tests: tests}}

  defp browser(%{tests: tests} = state), do: Enum.each(tests, &browser(state, &1))

  defp browser(%{url: url}, test),
    do: MenuBrowser.run("side_menu.spec.mjs", url, test, ["side-menu-1440"])
end

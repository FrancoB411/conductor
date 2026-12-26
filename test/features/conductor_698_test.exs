defmodule Conductor.Features.Conductor698Test do
  # dendral/conductor#698: the browser keeps the side menu open or closed as the Owner left it on a wide screen. Only a
  # real browser keeps localStorage and shows the first paint, so each scenario is tagged e2e (`mix test --only e2e`,
  # the job e2e of CI). A Given step names the tests of test/visual/side_menu.spec.mjs that hold its scenario, and each
  # Then step reads their result. The first one starts Conductor on a free port and runs all tests of @tests
  # (Conductor.MenuBrowser, conductor#771). A browser test closes, opens and reloads the menu itself, so a When step
  # only names the act.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the browser's LiveView processes share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-698.feature"

  alias Conductor.MenuBrowser

  # The browser steps build the assets and run Playwright, so a step may take more than ExUnit's 60 s. A tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  # Every browser test of this file, with its project.
  @tests Map.new(
           [
             "a closed side menu stays closed after a reload",
             "a closed side menu loads with no slide and no flash",
             "a closed side menu stays closed on another page",
             "a side menu opened again stays open after a reload",
             "an update of the page keeps the side menu as the Owner left it",
             "a big card opens its page with the side menu open",
             "a phone loads with a closed side menu",
             "a press on a phone or on the start page saves no choice",
             "the side menu loads open when the browser refuses the storage"
           ],
           &{&1, ["side-menu-1440"]}
         )

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The Owner closes the menu and reloads

  defgiven ~r/^the Progress page at 1440 px with its side menu open\z/, _, _ do
    proves(["a closed side menu stays closed after a reload"])
  end

  defwhen(~r/^the Owner closes the side menu and reloads the page\z/, _, _, do: :ok)

  defthen ~r/^the menu does not slide or flash during the load\z/, _, _ do
    browser("a closed side menu loads with no slide and no flash")
  end

  # Scenario: The choice holds on another page

  defgiven ~r/^the Owner closed the side menu on the Progress page\z/, _, _ do
    proves(["a closed side menu stays closed on another page"])
  end

  defwhen(~r/^the Owner opens the Controls page at 1440 px\z/, _, _, do: :ok)

  # Scenario: The Owner opens the menu again

  defgiven ~r/^a side menu that the Owner closed\z/, _, _ do
    proves([
      "a side menu opened again stays open after a reload",
      "an update of the page keeps the side menu as the Owner left it",
      "a big card opens its page with the side menu open"
    ])
  end

  defwhen(~r/^the Owner opens it and reloads the page\z/, _, _, do: :ok)

  defthen ~r/^the page loads with its side menu open\z/, _, %{tests: tests} do
    Enum.each(tests, &browser/1)
  end

  # Scenario: A phone still loads with a closed menu. The browser test makes the window 390 px wide itself, as one
  # browser holds the choice of the wide screen.

  defgiven ~r/^the Owner left the side menu open at 1440 px\z/, _, _ do
    proves([
      "a phone loads with a closed side menu",
      "a press on a phone or on the start page saves no choice"
    ])
  end

  defwhen(~r/^the Progress page loads at 390 px\z/, _, _, do: :ok)

  # Scenario: The browser refuses the storage

  defgiven ~r/^a browser that refuses localStorage\z/, _, _ do
    proves(["the side menu loads open when the browser refuses the storage"])
  end

  defwhen(~r/^the Progress page loads at 1440 px\z/, _, _, do: :ok)

  defthen ~r/^the page loads with its side menu open, as today\z/, _, %{tests: tests} do
    Enum.each(tests, &browser/1)
  end

  # Scenarios 1, 2 and 4

  defthen ~r/^the page loads with its side menu closed\z/, _, %{tests: tests} do
    Enum.each(tests, &browser/1)
  end

  # Names the browser tests that prove the first Then step of the scenario.
  defp proves(tests), do: {:ok, %{tests: tests}}

  defp browser(test), do: MenuBrowser.run_once("side_menu.spec.mjs", @tests, test)
end

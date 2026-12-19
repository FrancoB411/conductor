defmodule Conductor.Features.Conductor535Test do
  # dendral/conductor#535: the Controls page reads its values through the controls Query of the API, which asks the
  # Authorizer, and gets each Event through `EventBus.subscribe/0`, as the Progress page does. Before it, the page
  # called the StateKeeper and subscribed to the topic of the EventBus by hand.
  # Each Event here comes from the EventBus, never from a message that the test sends to the page: the StateKeeper
  # publishes the BuildQueue Event at a real pass, and the test publishes the LimitChanged Event on the EventBus.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-535.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Inputs.API.Authenticator
  alias Conductor.Inputs.API.Queries.Controls
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{conn: build_conn()}}
  end

  # Scenario: The Owner opens the Controls page

  defgiven ~r/^saved Settings with an Engineer limit of 3\z/, _, _context do
    {:ok, _settings} = StateKeeper.save_settings(%{"max_running_cards" => 3})
    :ok
  end

  defwhen ~r/^the Owner opens \/controls\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the page shows the Engineer limit 3, which the controls Query gave\z/, _, %{
    view: view
  } do
    assert {:ok, %{settings: %{"max_running_cards" => 3}}} = query()
    assert has_element?(view, "#engineer-limit", "3")
    :ok
  end

  # Scenario: A pass of the Build queue

  defgiven ~r/^the Controls page is open\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    assert has_element?(view, "#engineer-limit", "6")
    {:ok, %{view: view}}
  end

  defwhen ~r/^the EventBus delivers a BuildQueue Event or a LimitChanged Event\z/, _, %{
    view: view
  } do
    # A pass with the limit 4 whose Engineers Fact names one running Engineer: the StateKeeper publishes the BuildQueue
    # Event of one running Engineer.
    {:ok, _settings} = StateKeeper.save_settings(%{"max_running_cards" => 4})
    running = %Engineer{card: "conductor##{System.unique_integer([:positive])}", session: "s-535"}
    :ok = StateKeeper.update(%Engineers{engineers: [running]})
    _html = loaded(view)

    after_queue = %{
      running: text(view, "#engineers-running"),
      limit: text(view, "#engineer-limit")
    }

    # A move of the limit to 5.
    {:ok, _settings} = StateKeeper.save_settings(%{"max_running_cards" => 5})
    :ok = EventBus.publish(%LimitChanged{from: 4, to: 5, period: "2026-W51", text: "Raised."})
    _html = loaded(view)

    {:ok, %{after_queue: after_queue}}
  end

  defthen ~r/^the page reads the controls Query again and shows the new counts and limit\z/,
          _,
          %{view: view, after_queue: after_queue} do
    assert after_queue == %{running: "1", limit: "4"}

    assert {:ok, %{running: 1, settings: %{"max_running_cards" => 5}}} = query()
    assert has_element?(view, "#engineers-running", "1")
    assert has_element?(view, "#engineer-limit", "5")
    :ok
  end

  # Scenario: The StateKeeper does not answer

  defgiven ~r/^the StateKeeper does not answer\z/, _, _context do
    # The StateKeeper is gone; the next test gets it back, whether this one passes or not.
    on_exit(fn -> Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper) end)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  defwhen ~r/^the page reads the controls Query\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the page shows the notice that Conductor could not read the Settings\z/,
          _,
          %{view: view} do
    assert {:error, _reason} = query()
    assert has_element?(view, "[role=alert]", "could not read the Settings")
    refute has_element?(view, "#engineers")
    :ok
  end

  # The controls Query with the scope of a page: the Owner's.
  defp query, do: Controls.run(Authenticator.page_scope())

  # The text of one element of the page, trimmed.
  defp text(view, selector) do
    view
    |> element(selector)
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.trim()
  end
end

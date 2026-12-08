defmodule ConductorWeb.PageController do
  use ConductorWeb, :controller

  @doc """
  The landing page, /landing (conductor#46; the start page took / in conductor#363): what Conductor does, for each visitor to its home URL. The root layout starts it
  on the centered wing mark (`splash`) until its fonts and its `hero` picture are ready, so nothing flashes.
  """
  @spec home(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def home(conn, _params) do
    render(conn, :home,
      page_title: "Conductor: leave your agents working, come back to merged code",
      splash: true,
      hero: ~p"/images/hero-threshold.webp",
      body_class:
        "graphite lights relative isolate min-h-dvh overflow-x-hidden bg-base-200 font-sans text-base-content antialiased"
    )
  end

  @doc """
  /docs, and /docs/ (conductor#372): the endpoint serves only the files of the Docs, so a bare /docs leads to their start
  page, `ConductorWeb.ScreenComponents.docs_path/0`.
  """
  @spec docs(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def docs(conn, _params), do: redirect(conn, to: ConductorWeb.ScreenComponents.docs_path())
end

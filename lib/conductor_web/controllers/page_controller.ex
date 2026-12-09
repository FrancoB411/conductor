defmodule ConductorWeb.PageController do
  use ConductorWeb, :controller

  alias ConductorWeb.{LandingPage, ScreenComponents}

  @doc """
  The landing page, /landing (conductor#46; the start page took / in conductor#363): what Conductor does, for each
  visitor, with the assigns of `ConductorWeb.LandingPage`.
  """
  @spec home(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def home(conn, _params),
    do: render(conn, :home, LandingPage.assigns(ScreenComponents.docs_path()))

  @doc """
  /docs, and /docs/ (conductor#372): the endpoint serves only the files of the Docs, so a bare /docs leads to their start
  page, `ConductorWeb.ScreenComponents.docs_path/0`.
  """
  @spec docs(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def docs(conn, _params), do: redirect(conn, to: ScreenComponents.docs_path())
end

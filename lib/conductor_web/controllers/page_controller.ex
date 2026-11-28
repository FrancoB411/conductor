defmodule ConductorWeb.PageController do
  use ConductorWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end

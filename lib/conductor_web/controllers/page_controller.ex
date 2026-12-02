defmodule ConductorWeb.PageController do
  use ConductorWeb, :controller

  alias Conductor.Runtime.StateKeeper

  @spec home(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def home(conn, _params) do
    # shortcut: old-form move Card Commands, removed by conductor#79
    render(conn, :home, old_form_moves: StateKeeper.old_form_moves())
  end
end

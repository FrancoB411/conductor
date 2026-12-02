defmodule ConductorWeb.PageControllerTest do
  use ConductorWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Peace of mind from prototype to production"
  end

  # Integration: the signal of conductor#64 for the end of the old form of the move Card Command.
  test "GET / shows the number of move Card Commands in the old form that ObanUniqueJob has not run",
       %{conn: conn} do
    :ok =
      Conductor.Runtime.ObanUniqueJob.enqueue(%{
        command: :move_card,
        card: "c#1",
        fingerprint: "c#1:review"
      })

    document = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

    assert document |> LazyHTML.query("#old-form-moves span") |> LazyHTML.text() == "1"
  end
end

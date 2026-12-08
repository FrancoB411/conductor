defmodule ConductorWeb.PageControllerTest do
  # conductor#372: the endpoint serves the files of the Docs, and /docs and /docs/ lead to their start page.
  use ConductorWeb.ConnCase, async: true

  for path <- ["/docs", "/docs/"] do
    test "#{path} leads to the start page of the Docs", %{conn: conn} do
      conn = get(conn, unquote(path))
      assert redirected_to(conn) == "/docs/index.html"
      assert get(recycle(conn), "/docs/index.html").status == 200
    end
  end
end

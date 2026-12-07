defmodule ConductorWeb.StorybookTest do
  # The component gallery at /storybook (conductor#248): its routes, and the side menu that the Owner opens. The Card
  # test (test/features/conductor_248_test.exs) draws each story state; this test opens the Storybook as a browser does.
  use ConductorWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Storybook.Screen

  test "the side menu of the Storybook holds the open folder of the screen parts", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/storybook/screen/trend_line")

    assert has_element?(view, "#psb-sidebar", "Screen parts")
    assert has_element?(view, "#psb-sidebar", "Trend Line")
    assert has_element?(view, "#psb-sidebar", "Wing Mark")
  end

  # phoenix_storybook reads the index of each folder when it compiles the backend, so the menu above shows these names
  # before cover counts a call; this test reads them as the backend does.
  test "the index of each folder names it as the side menu shows it" do
    assert Storybook.Root.folder_name() == "Conductor"
    assert Screen.folder_name() == "Screen parts"
    assert Screen.folder_open?()
  end

  test "the routes add /storybook and its assets where phoenix_storybook is loaded" do
    require ConductorWeb.StorybookRoutes

    routes = Macro.expand_once(quote(do: ConductorWeb.StorybookRoutes.routes()), __ENV__)
    code = Macro.to_string(routes)

    assert code =~ "storybook_assets()"
    assert code =~ ~s{live_storybook("/storybook", backend_module: ConductorWeb.Storybook)}
  end
end

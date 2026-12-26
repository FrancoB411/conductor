defmodule Conductor.Runtime.Deploy.TesterTest do
  @moduledoc """
  The smoke test of a standby (lib/conductor/runtime/deploy/tester.ex, conductor#40). Its Board read goes through the
  Gitea module of the GitHost Adapter, and replays the recorded real answer `test/cassettes/gitea_cards_in_build.json`
  (contract level, AGENTS.md "Testing").
  """

  # Not async: the tests change the Deploy config, and the cassette makes Gitea the GitHost Adapter of the app.
  use ExUnit.Case, async: false

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2]

  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.DeployPage
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy.Tester

  @moduletag :tmp_dir

  test "a standby whose page answers and that reads the Board through Gitea passes, and the result is kept",
       %{tmp_dir: tmp} do
    port = DeployPage.serve()
    DeployWorld.configure(%{home: tmp}, "green", ports: %{"blue" => 1, "green" => port})

    assert with_gitea("gitea_cards_in_build", fn -> Tester.run("green", "abc") end) == :ok
    assert Tester.read("green") == %{commit: "abc", result: :ok}
    assert File.read!(Path.join(tmp, "smoke-green")) == "abc\nok\n"
  end

  test "a standby whose page does not answer fails, and the result names the check", %{
    tmp_dir: tmp
  } do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(socket)
    :gen_tcp.close(socket)

    DeployWorld.configure(%{home: tmp}, "green",
      ports: %{"blue" => 1, "green" => port},
      smoke_secs: 0
    )

    assert {:error, "its web page: the page did not answer: " <> _} = Tester.run("green", "abc")
    assert %{commit: "abc", result: {:error, "its web page: " <> _}} = Tester.read("green")
  end

  test "a page that answers an error fails the smoke test", %{tmp_dir: tmp} do
    port = DeployPage.serve(500)

    DeployWorld.configure(%{home: tmp}, "green",
      ports: %{"blue" => 1, "green" => port},
      smoke_secs: 0
    )

    assert Tester.run("green", "abc") == {:error, "its web page: the page answered HTTP 500"}
  end

  test "a smoke test that fails gives its error before the wait of the working copy ends (conductor#783)",
       %{tmp_dir: tmp} do
    port = DeployPage.serve(500)
    ports = %{"blue" => 1, "green" => port}
    DeployWorld.configure(%{home: tmp}, "green", ports: ports, smoke_secs: 5)

    {micros, result} = :timer.tc(fn -> Tester.run("green", "abc") end)
    assert result == {:error, "its web page: the page answered HTTP 500"}
    assert micros < 5_000_000
  end

  test "a Board read that fails fails the smoke test, and names the error of the GitHost", %{
    tmp_dir: tmp
  } do
    port = DeployPage.serve()

    DeployWorld.configure(%{home: tmp}, "green",
      ports: %{"blue" => 1, "green" => port},
      smoke_secs: 0
    )

    host = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, Conductor.Adapters.GitHost.Gitea)
    on_exit(fn -> Application.put_env(:conductor, :git_host, host) end)
    Twin.new_org()
    Twin.fail_board(:projects, 500)

    assert {:error, "the Board: the Board read failed: " <> _} = Tester.run("green", "abc")
  end

  test "a smoke file with no result in it reads as an error", %{tmp_dir: tmp} do
    DeployWorld.configure(%{home: tmp}, "green")
    File.write!(Path.join(tmp, "smoke-green"), "abc\nhalf\n")

    assert Tester.read("green") == %{
             commit: "abc",
             result: {:error, "the smoke file holds no result: half"}
           }
  end

  test "a copy with no smoke result has none", %{tmp_dir: tmp} do
    DeployWorld.configure(%{home: tmp}, "green")
    assert Tester.read("green") == nil
  end
end

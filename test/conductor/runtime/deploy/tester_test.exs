defmodule Conductor.Runtime.Deploy.TesterTest do
  @moduledoc """
  The smoke test of a standby (lib/conductor/runtime/deploy/tester.ex, conductor#40). Its Board read goes through the
  Gitea module of the GitHost Adapter, and replays the recorded real answer `test/cassettes/gitea_cards_in_build.json`
  (contract level, AGENTS.md "Testing").
  """

  # Not async: the tests change the Deploy config, and the cassette makes Gitea the GitHost Adapter of the app.
  use ExUnit.Case, async: false

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea: 2]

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

  test "a copy with no smoke result has none", %{tmp_dir: tmp} do
    DeployWorld.configure(%{home: tmp}, "green")
    assert Tester.read("green") == nil
  end
end

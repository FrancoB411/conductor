defmodule Conductor.Adapters.GitHost.Gitea.DependencyTest do
  # dendral/conductor#338: the Gitea module writes and removes a dependency of a Card on another Card. It sends `POST`
  # and `DELETE` to the Card's dependencies, with the blocking Card's owner, repo and number, as Gitea's API spec
  # names the body (`IssueMeta`). Gitea answers HTTP 500 for a dependency that exists already (harness#382), so a
  # refused write reads the dependencies again, and succeeds when the wanted state holds.
  # The request tests answer on a `Req.Test` stub; the others run on the Gitea twin, each in its own test org, so the
  # tests are async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Plug.Conn
  alias Req.Test

  @path "/api/v1/repos/dendral/conductor/issues/81/dependencies"

  describe "the request" do
    test "a link sends POST and an unlink sends DELETE, with the blocker's owner, repo and number" do
      requests =
        on_stub(fn _conn -> {201, %{"number" => 81}} end, fn ->
          assert Gitea.link_blocker("conductor#81", "app-template#35") == :ok
          assert Gitea.unlink_blocker("conductor#81", "Dendral-Platform/harness#738") == :ok
        end)

      assert requests == [
               {"POST", @path, %{"owner" => "dendral", "repo" => "app-template", "index" => 35}},
               {"DELETE", @path,
                %{"owner" => "Dendral-Platform", "repo" => "harness", "index" => 738}}
             ]
    end

    test "a write that Gitea refuses, while the wanted state holds, succeeds (harness#382)" do
      linked = [
        %{
          "number" => 35,
          "title" => "A blocker",
          "state" => "open",
          "repository" => %{"full_name" => "dendral/app-template"}
        }
      ]

      requests =
        on_stub(
          fn
            %{method: "GET"} -> {200, linked}
            _write -> {500, %{"message" => "already exists"}}
          end,
          fn -> assert Gitea.link_blocker("conductor#81", "app-template#35") == :ok end
        )

      assert [{"POST", @path, _body}, {"GET", @path, _none}] = requests
    end

    test "a Gitea that is down gives the write's own error" do
      on_stub(fn _conn -> {500, %{"message" => "down"}} end, fn ->
        assert {:error, "Gitea answered 500: " <> _body} =
                 Gitea.link_blocker("conductor#81", "app-template#35")

        assert {:error, "Gitea answered 500: " <> _body} =
                 Gitea.unlink_blocker("conductor#81", "app-template#35")
      end)
    end
  end

  describe "on the Gitea twin" do
    setup do
      Twin.new_org()
      {:ok, %{card: Twin.add_card(), blocker: Twin.add_card()}}
    end

    test "a second link of the same pair succeeds with no change", %{card: card, blocker: blocker} do
      assert Gitea.link_blocker(card, blocker) == :ok
      assert Gitea.link_blocker(card, blocker) == :ok
      assert {:ok, [%{card: ^blocker}]} = Gitea.blockers(card)
    end

    test "an unlink of a pair that is not linked succeeds with no change", %{
      card: card,
      blocker: blocker
    } do
      Twin.depend(card, blocker)
      assert Gitea.unlink_blocker(card, blocker) == :ok
      assert Gitea.unlink_blocker(card, blocker) == :ok
      assert Gitea.blockers(card) == {:ok, []}
    end

    test "a refused link of a pair that is not linked is an error", %{
      card: card,
      blocker: blocker
    } do
      Twin.fail(card, :link_blocker, 500)
      assert {:error, "Gitea answered 500: " <> _body} = Gitea.link_blocker(card, blocker)
      assert Gitea.blockers(card) == {:ok, []}
    end

    test "a blocker that is no issue is an error", %{card: card} do
      assert {:error, "Gitea answered 404: " <> _body} =
               Gitea.link_blocker(card, "conductor#9999")

      assert Gitea.blockers(card) == {:ok, []}
    end
  end

  # Runs `fun` with each request of the Gitea module on a `Req.Test` stub that answers by `answer`, and gives each
  # request as `{method, path, body}`, oldest first.
  defp on_stub(answer, fun) do
    test = self()

    Test.stub(Gitea, fn conn ->
      {:ok, body, conn} = Conn.read_body(conn)
      json = if body == "", do: nil, else: Jason.decode!(body)
      send(test, {:request, {conn.method, conn.request_path, json}})
      {status, reply} = answer.(conn)
      conn |> Conn.put_status(status) |> Test.json(reply)
    end)

    Route.cassette(fun)
    collect([])
  end

  defp collect(requests) do
    receive do
      {:request, request} -> collect([request | requests])
    after
      0 -> Enum.reverse(requests)
    end
  end
end

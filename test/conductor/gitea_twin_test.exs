defmodule Conductor.GiteaTwinTest do
  # dendral/conductor#63: the Gitea twin fails loud on a call it does not know, and fails on demand, so a test covers
  # what the Gitea Adapter does when a Gitea call fails. Each test has its own test repository, so the tests are async.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.GiteaTwin

  setup do
    card = GiteaTwin.add_card(GiteaTwin.new_repo())
    GiteaTwin.open_pull_request(card, "c0ffee1")
    {:ok, %{card: card}}
  end

  test "a call the twin does not know answers 501, and the answer names the call" do
    response = Req.get!(GiteaTwin.url() <> "/api/v1/version", retry: false)

    assert response.status == 501
    assert response.body["message"] == "the Gitea twin has no route for GET /api/v1/version"
  end

  test "a failure on demand answers its status once, and the Gitea Adapter's error names it", %{
    card: card
  } do
    GiteaTwin.fail(card, :pulls, 500)
    assert {:error, "Gitea answered 500: " <> message} = Gitea.pull_request(card)
    assert message =~ "failed on demand: GET /api/v1/repos/dendral/#{repo(card)}/pulls"

    assert {:ok, %{head: "c0ffee1"}} = Gitea.pull_request(card)
  end

  test "a failure on demand of 404 on the CI result is an error of the Gitea Adapter", %{
    card: card
  } do
    GiteaTwin.fail(card, :status, 404)
    assert {:error, "Gitea answered 404: " <> _message} = Gitea.pull_request(card)
  end

  test "a failure on demand of a timeout raises in the Gitea Adapter, and the twin keeps no change",
       %{
         card: card
       } do
    GiteaTwin.fail(card, :labels, :timeout)

    assert_raise Req.TransportError, ~r/timeout/, fn -> Gitea.add_label(card, "Building") end
    assert GiteaTwin.labels(card) == []
  end

  test "a failure on demand hits only the Card's own repository", %{card: card} do
    other = GiteaTwin.add_card(GiteaTwin.new_repo())
    GiteaTwin.fail(card, :labels, 500)

    assert Gitea.add_label(other, "Building") == :ok
    assert {:error, "Gitea answered 500: " <> _message} = Gitea.add_label(card, "Building")
  end

  defp repo(card), do: card |> String.split("#") |> hd()
end

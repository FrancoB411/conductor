defmodule Conductor.Adapters.GitHost.GiteaTest do
  # dendral/conductor#17: the Gitea module reads recorded real Gitea answers (test/cassettes/gitea_*.json) correctly.
  # Contract level: CI replays each cassette with no network (Conductor.GiteaCassette).
  use ExUnit.Case, async: true

  import Conductor.GiteaCassette, only: [with_cassette: 2, requests: 1, read: 1]

  alias Conductor.Adapters.GitHost.Gitea

  test "reads the column of a Card from the columns of the Conductor project" do
    with_cassette("gitea_column_build", fn plug ->
      assert Gitea.column("conductor#17", plug: plug) == {:ok, "Build"}
    end)
  end

  test "a Card in no column of the Conductor project is not in the project" do
    with_cassette("gitea_merge_other_project", fn plug ->
      assert Gitea.column("harness#564", plug: plug) == {:error, :not_in_project}
    end)
  end

  test "reads the merged pull request whose first line closes the Card, with the CI result of its newest commit" do
    with_cassette("gitea_pull_request_merged", fn plug ->
      assert Gitea.pull_request("conductor#15", plug: plug) ==
               {:ok,
                %{
                  number: 16,
                  head: "5f2993ba3c06477a55c7603467fdb48cdcbd599f",
                  ci: "success",
                  merged: true
                }}
    end)
  end

  test "a Card that no pull request closes has no pull request" do
    with_cassette("gitea_pull_request_none", fn plug ->
      assert Gitea.pull_request("conductor#11", plug: plug) == {:ok, nil}
    end)
  end

  test "the merge names the commit that CI checked, and Gitea's refusal is an error that names it" do
    [{"POST", _uri, body}] =
      Enum.filter(requests("gitea_merge_refused"), &(elem(&1, 0) == "POST"))

    head = Jason.decode!(body)["head_commit_id"]

    with_cassette("gitea_merge_refused", fn plug ->
      assert {:error, {:not_merged, ^head, "Gitea answered " <> _why}} =
               Gitea.merge("conductor#17", head, plug: plug)
    end)

    assert Jason.decode!(body) == %{"Do" => "merge", "head_commit_id" => head}
  end

  test "no cassette holds a token, an Authorization header or an email address other than the filter's" do
    for path <- Path.wildcard("test/cassettes/*.json") do
      name = Path.basename(path, ".json")
      text = File.read!(path)

      for %{"request" => request} <- read(name)["interactions"],
          do:
            refute(
              Map.has_key?(request["headers"], "authorization"),
              "#{path} holds an Authorization header"
            )

      refute text =~ ~r/token=(?!<REDACTED>)\w/, "#{path} holds a token"

      assert Enum.uniq(Regex.scan(~r/[\w.+-]+@[\w-]+(?:\.[\w-]+)+/, text)) --
               [["user@example.com"]] == [],
             path
    end
  end
end

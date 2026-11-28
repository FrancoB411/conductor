defmodule Conductor.GuidelinesTest do
  # app-template#13: every product app holds the app template's engineering-guidelines.md, and CI says when one drifts.
  use ExUnit.Case, async: true

  alias Conductor.Guidelines

  # SHA-256 of sections 1 to 5, the text of the card's What It Is, as Franco approved it on Wed 2026-11-11 at about
  # 5:00 PM EST. A change of wording goes back to him, then here. Section 6 (app-template#18) and later sections have
  # their own card's scenario test.
  @approved "40a40bc4772b3225ee29898c52e15e7379df4274184a64cdaf257791072c9b93"

  @cassette [
    cassette_dir: "test/cassettes",
    match_requests_on: [:method, :uri, :query],
    filter_request_headers: ["authorization", "x-api-key", "cookie"],
    filter_response_headers: ["set-cookie"],
    filter_sensitive_data: [{~r/token=[\w-]+/, "token=<REDACTED>"}]
  ]

  test "sections 1 to 5 hold the approved text, word for word" do
    [approved | _] =
      Guidelines.file_name() |> File.read!() |> String.split("\n\n## 6. ", parts: 2)

    hash = :crypto.hash(:sha256, approved <> "\n") |> Base.encode16(case: :lower)

    assert hash == @approved
  end

  describe "compare/3" do
    test "simple: the same text passes" do
      assert Guidelines.compare("dendral/app", "a\n", "a\n") == :ok
    end

    test "zero: two empty files pass" do
      assert Guidelines.compare("dendral/app", "", "") == :ok
    end

    test "boundary: one changed character fails and names the app" do
      assert {:error, message} = Guidelines.compare("dendral/app", "guidelines.", "guidelines!")

      assert message =~
               "engineering-guidelines.md of dendral/app differs from dendral/app-template's"
    end

    test "boundary: a lost final newline fails" do
      assert {:error, _} = Guidelines.compare("dendral/app", "a", "a\n")
    end
  end

  describe "check/2" do
    test "one: the app template's own file is its source and needs no network" do
      assert Guidelines.check("dendral/app-template", []) == :ok
    end

    test "exceptional: no server gives no verdict for the app's own file" do
      assert {:error, message} = Guidelines.check("dendral/app", [])
      assert message =~ "no verdict for dendral/app"
    end
  end

  describe "check_copy/3" do
    test "one: the app template is its own source, whatever its text" do
      assert Guidelines.check_copy("dendral/app-template", {:ok, "anything\n"}, []) == :ok
    end

    test "zero: an app with no file fails and names it" do
      assert Guidelines.check_copy("dendral/app", {:error, :enoent}, []) ==
               {:error,
                "dendral/app has no engineering-guidelines.md: copy dendral/app-template's file into dendral/app"}
    end

    test "exceptional: no server gives no verdict, never a pass" do
      assert {:error, message} = Guidelines.check_copy("dendral/app", {:ok, "text\n"}, [])
      assert message =~ "no verdict for dendral/app"
    end

    test "exceptional: a refused connection names the reason" do
      req = [plug: &Req.Test.transport_error(&1, :econnrefused)]

      assert {:error, "cannot read dendral/app-template's engineering-guidelines.md: " <> reason} =
               Guidelines.check_copy("dendral/app", {:ok, "text\n"},
                 server: "http://gitea",
                 req: req
               )

      assert reason =~ "refused"
    end

    # Contract: Gitea's recorded answer for the raw file on master before this card merged
    # (test/cassettes/gitea_guidelines_missing.json).
    test "interface: the template's file missing in Gitea fails with its status" do
      ReqCassette.with_cassette("gitea_guidelines_missing", @cassette, fn plug ->
        assert Guidelines.check_copy("dendral/app", {:ok, "text\n"},
                 server: "http://127.0.0.1:3000",
                 token: System.get_env("GITEA_TOKEN"),
                 req: [plug: plug]
               ) ==
                 {:error,
                  "cannot read dendral/app-template's engineering-guidelines.md: Gitea answered 404: " <>
                    "the file is not on master, or GITEA_TOKEN may not read dendral/app-template"}
      end)
    end

    test "exceptional: a refused token names the token" do
      req = [plug: &Plug.Conn.send_resp(&1, 401, "")]

      assert {:error, message} =
               Guidelines.check_copy("dendral/app", {:ok, "text\n"},
                 server: "http://gitea",
                 req: req
               )

      assert message =~
               "Gitea answered 401: the file is not on master, or GITEA_TOKEN may not read"
    end

    test "exceptional: a server error names its status" do
      req = [plug: &Plug.Conn.send_resp(&1, 500, "")]

      assert Guidelines.check_copy("dendral/app", {:ok, "text\n"},
               server: "http://gitea",
               req: req
             ) ==
               {:error,
                "cannot read dendral/app-template's engineering-guidelines.md: Gitea answered 500"}
    end
  end
end

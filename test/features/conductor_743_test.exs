defmodule Conductor.Features.Conductor743Test do
  # dendral/conductor#743: the filter hides the secret of the Gitea login header and of an Elixir map. The error text
  # is the one of a failed Deploy, and the TechLead reads the to-do Query through the real Endpoint. Each secret here is
  # made up. Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the named StateKeeper holds the failed Deploy.
  use Cabbage.Feature, async: false, file: "conductor-743.feature"

  alias Conductor.Core.Helpers.Redact
  alias Conductor.Test.FailedDeploy

  setup tags, do: FailedDeploy.setup(tags)

  # Scenario: The header of Gitea

  defgiven ~r/^an error text with an Authorization header of the form "token" and a secret\z/,
           _,
           _context do
    {:ok,
     %{
       text: "the request failed\nAuthorization: token made-up-1\nHTTP 500",
       shown: "the request failed\nAuthorization: [REDACTED]\nHTTP 500"
     }}
  end

  # Scenario: A map of Elixir

  defgiven ~r/^an error text with a map whose key "token" points to a secret\z/, _, _context do
    {:ok,
     %{
       text: ~s(no match of %{"token" => "made-up-1", "id" => 7}),
       shown: ~s(no match of %{"token" => [REDACTED], "id" => 7})
     }}
  end

  defwhen ~r/^Conductor puts the text into a to-do list\z/, _, %{conn: conn, text: text} do
    {:ok, %{item: FailedDeploy.item(conn, text)}}
  end

  defthen ~r/^the text shows \[REDACTED\] in the place of the secret\z/,
          _,
          %{item: item, shown: shown} do
    assert item["error"] == shown
    assert item["log_tail"] == shown
    :ok
  end

  # Scenario: A normal sentence stays

  defgiven ~r/^a text that says "(?<text>[^"]+)"\z/, %{text: text}, _context do
    {:ok, %{text: text}}
  end

  defwhen ~r/^the filter reads it\z/, _, %{text: text} do
    {:ok, %{read: Redact.redact(text), found: Redact.scan(text, [])}}
  end

  defthen ~r/^the text stays as it is\z/, _, %{text: text, read: read, found: found} do
    assert read == text
    assert found == []
    :ok
  end
end

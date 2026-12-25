defmodule Conductor.Features.Conductor756Test do
  # dendral/conductor#756: Conductor hides a secret behind quotes and escaped quotes. The text is the log tail of a
  # failed Deploy, and the TechLead reads the to-do Query through the real Endpoint. The shell filter hides the same
  # spellings: test/conductor/conductor_command_test.exs. Each secret here is made up.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the named StateKeeper holds the failed Deploy.
  use Cabbage.Feature, async: false, file: "conductor-756.feature"

  alias Conductor.Test.FailedDeploy

  setup tags, do: FailedDeploy.setup(tags)

  defgiven ~r/^a failed test prints the header with its name in quotes\z/, _, _context do
    {:ok,
     %{
       text: ~S"""
       left: [{"authorization", "token made-up-1"}, {"id", "7"}]
       right: {"Authorization": "token made-up-1", "id": 7}
       """,
       shown: ~S"""
       left: [{"authorization", [REDACTED]}, {"id", "7"}]
       right: {"Authorization": [REDACTED], "id": 7}
       """
     }}
  end

  defgiven ~r/^a log line holds a map with a secret, and a backslash before each quote\z/,
           _,
           _context do
    {:ok,
     %{
       text: ~S(got: "%{\"token\" => \"made-up-1\", \"id\" => 7}"),
       shown: ~S(got: "%{\"token\" => [REDACTED], \"id\" => 7}")
     }}
  end

  defgiven ~r/^a secret in quotes with an escaped quote in its middle\z/, _, _context do
    {:ok, %{text: ~S(password: "made-up\"made up 1" ok), shown: "password: [REDACTED] ok"}}
  end

  defgiven ~r/^a sentence with the word "authorization" and no value\z/, _, _context do
    text =
      ~S(The request has no "authorization", so Gitea refused the authorization of the session.)

    {:ok, %{text: text, shown: text}}
  end

  defwhen ~r/^Conductor shows the (log tail of that test|log line|text|sentence)\z/,
          _,
          %{conn: conn, text: text} do
    {:ok, %{read: FailedDeploy.item(conn, text)["log_tail"]}}
  end

  defthen ~r/^the value is hidden and the name stays\z/, _, %{read: read, shown: shown} do
    assert read == shown
    :ok
  end

  defthen ~r/^no part of the value shows, before or after the escaped quote\z/,
          _,
          %{read: read, shown: shown} do
    assert read == shown
    refute read =~ "made"
    :ok
  end

  defthen ~r/^the sentence stays as it is\z/, _, %{read: read, shown: shown} do
    assert read == shown
    :ok
  end
end

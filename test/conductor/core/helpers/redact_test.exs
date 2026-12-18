defmodule Conductor.Core.Helpers.RedactTest do
  # The secret check refuses each key value and lets a reference to a variable through (conductor#518).
  use ExUnit.Case, async: true

  alias Conductor.Core.Helpers.Redact

  doctest Redact

  @paths ["/home/s"]

  describe "a reference to another variable" do
    test "the scan finds no secret in a line that sets one key from another by name" do
      for line <- [
            "export NEW_API_TOKEN=$OLD_API_TOKEN",
            "export NEW_API_TOKEN=${OLD_API_TOKEN}",
            ~s(GITEA_TOKEN="$GITEA_TOKEN_2" make start),
            "SECRET_KEY_BASE=$_BASE; echo ok"
          ] do
        assert Redact.scan(line, @paths) == [], line
        assert Redact.redact(line) == line, line
      end
    end
  end

  describe "a real value" do
    test "the scan refuses a literal value after a secret name, as before" do
      for line <- [
            "export NEW_API_TOKEN=ghp_9xK2mQ",
            "API_KEY: abc123",
            # A value that only starts with `$` is no reference: a hash, or a sign inside the name.
            "PASSWORD_HASH=$2b$12$abcdefgh",
            "DB_PASSWORD=$abc!x",
            "TOKEN=${OLD}x9"
          ] do
        assert Redact.scan(line, @paths) == ["the value of a secret name"], line
        assert Redact.redact(line) =~ "[REDACTED]", line
      end
    end
  end
end

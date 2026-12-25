defmodule Conductor.Core.Helpers.RedactTest do
  # The secret check refuses each key value and lets a reference to a variable through (conductor#518). It hides the
  # whole value of an Authorization header, and the value after the `=>` of an Elixir map (conductor#743). The table of
  # test/conductor/conductor_command_test.exs holds each spelling with quotes, for both filters (conductor#756).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Helpers.Redact

  doctest Redact

  @paths ["/home/s"]

  describe "a reference to another variable" do
    test "the scan finds no secret in a line that sets one key from another by name" do
      for line <- [
            "export NEW_API_TOKEN=$OLD_API_TOKEN",
            "export NEW_API_TOKEN=${OLD_API_TOKEN}",
            ~s(GITEA_TOKEN="$GITEA_TOKEN_2" make start),
            ~S("GITEA_TOKEN=\"$GITEA_TOKEN_2\" make start"),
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

  describe "an Authorization header" do
    test "with one word, two words or Bearer shows no part of its value" do
      for value <- ["made-up-1", "token made-up-1", "Bearer made-up-1", "Bearer madeup"],
          name <- ["Authorization: ", "authorization:", "Authorization : "] do
        assert Redact.redact("a\n#{name}#{value}\nb") == "a\n#{name}[REDACTED]\nb"
        assert "the value of an Authorization header" in Redact.scan(name <> value, @paths)
      end
    end

    test "in quotes ends at its closing quote, and holds quotes of the other kind" do
      # The value has its own name, so the Secret Scan reads no curl command with a login in this file.
      value = "token made-up-1"

      for {text, shown} <- [
            {"curl -H 'Authorization: #{value}' /api",
             "curl -H 'Authorization: [REDACTED]' /api"},
            {~s(curl -H "Authorization: #{value}" /api),
             ~s(curl -H "Authorization: [REDACTED]" /api)},
            {~s('Authorization: Digest name="x", response="made-up-1"' /api),
             "'Authorization: [REDACTED]' /api"},
            {~s(Authorization: Digest name="x", response="made-up-1"),
             "Authorization: [REDACTED]"}
          ],
          do: assert(Redact.redact(text) == shown)
    end

    test "in an inspected string ends at its own closing quote" do
      value = ~S(token made-up-1\\\"made-up-2)

      assert Redact.redact(~s("-H \\"Authorization: #{value}\\" /api")) ==
               ~S("-H \"Authorization: [REDACTED]\" /api")
    end

    test "with no value, or with a hidden value, holds no secret" do
      for line <- [
            "Authorization:",
            "Authorization: \nthe next line stays",
            "curl -H 'Authorization: ' /api",
            "Authorization: [REDACTED]",
            "Authorization: token [REDACTED]",
            ~s({"authorization": ""}),
            ~s({"authorization", "token [REDACTED]"}),
            "curl -H 'Authorization: Bearer [REDACTED]' /api"
          ] do
        assert Redact.scan(line, @paths) == [], line
        assert Redact.redact(line) == line, line
      end
    end
  end

  describe "a value after a secret name" do
    test "is hidden after =>, and in quotes with a space" do
      for {text, shown} <- [
            {~s(%{"token" => "made-up-1", "id" => 7}), ~s(%{"token" => [REDACTED], "id" => 7})},
            {~s(%{:api_key=>"made-up-1"}), "%{:api_key=>[REDACTED]}"},
            {"token => made-up-1, id", "token => [REDACTED], id"},
            {~s(password: "made up 1" ok), "password: [REDACTED] ok"},
            {"password: 'made up 1' ok", "password: [REDACTED] ok"},
            {~s(password: "made-up-1), "password: [REDACTED]"}
          ] do
        assert Redact.redact(text) == shown
        assert Redact.scan(text, @paths) == ["the value of a secret name"], text
      end
    end

    test "is hidden next to a header, each on its own line" do
      text =
        ~s(Authorization: token made-up-1\n%{"token" => "made-up-2", "secret" => "made-up-3"})

      assert Redact.redact(text) ==
               ~s(Authorization: [REDACTED]\n%{"token" => [REDACTED], "secret" => [REDACTED]})
    end

    test "that is empty, hidden or a reference stays" do
      for line <- [
            ~s(token: ""),
            ~s(%{"token" => "[REDACTED]"}),
            "token => [REDACTED]",
            "token => ${OLD}"
          ] do
        assert Redact.scan(line, @paths) == [], line
        assert Redact.redact(line) == line, line
      end
    end
  end

  test "a value of 1 MB with quotes and backslashes is hidden whole" do
    for part <- ["made up ", ~S(made\"up ), ~S(\\), "made'up"],
        open <- [~s({"authorization", "), ~s(%{"token" => "), ~s("Authorization: )] do
      value = String.duplicate(part, div(1_000_000, byte_size(part)))
      assert byte_size(Redact.redact(open <> value <> ~s("))) < 100
    end
  end

  # Each form of a secret, as the text before and after the secret (docs/laws/core.md, Laws 9.1.1 and 9.1.2).
  @forms [
    {"Authorization: ", ""},
    {"Authorization: token ", ""},
    {"Authorization: Bearer ", ""},
    {"curl -H 'Authorization: token ", "'"},
    {~s(curl -H "Authorization: Basic ), ~s(")},
    {"Bearer ", ""},
    {"Basic ", ""},
    {"GITEA_TOKEN=", ""},
    {"password: ", ""},
    {~s("api_key": "), ~s(")},
    {~s(%{"token" => "), ~s("})},
    {"%{secret: '", "'}"},
    {~s([{"authorization", "token ), ~s("}])},
    {~s({"Authorization": "), ~s("})},
    {~S("%{\"token\" => \"), ~S(\"}")},
    {~S("%{\"token\" => \"a\\\"b ), ~S(\"}")},
    {~S(password: "a\"b ), ~s(")},
    {"GET /api?token=", "&page=2"},
    {"git clone https://bot:", "@gitea:3000/x.git"}
  ]

  property "the secret of each form is never in the result, and a second run changes nothing" do
    check all(
            before <- string(:printable),
            rest <- string(:printable),
            {open, close} <- member_of(@forms),
            secret <- string([?a..?z, ?0..?9, ?_, ?-], min_length: 6),
            max_runs: 500
          ) do
      # The marks around the random part keep it out of the random text, and give a Bearer value its digit.
      secret = "s3" <> secret <> "9z"
      text = "#{before}\n#{open}#{secret}#{close}\n#{rest}"
      shown = Redact.redact(text)
      refute shown =~ secret
      assert shown =~ "[REDACTED]"
      assert Redact.scan(text, []) != []
      assert Redact.redact(shown) == shown
    end
  end
end

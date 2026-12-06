defmodule Conductor.Core.ReplyScanTest do
  # conductor#226: the scan of a reply and a tool output, as pure functions. Each secret form of
  # `Conductor.Core.Helpers.Redact` with a sample value matches, and its message names the form, never the value. Each
  # reply rule of the TechLead has a bad and a good reply, ported from the reply gate of the harness
  # (scripts/test-reply-gate.sh of the platform repo).
  use ExUnit.Case, async: true

  alias Conductor.Core.Helpers.Redact
  alias Conductor.Core.ReplyScan

  doctest ReplyScan

  @paths ["/home/dendral-session"]

  # Each secret form of Redact, with a sample value.
  @samples [
    {"a Bearer or Basic credential", "curl -H 'X: Bearer eyJhbGciOi.J9x-1'", "eyJhbGciOi.J9x-1"},
    {"a Bearer or Basic credential", "use Basic dXNlcjpwYXNzd29yZA== there",
     "dXNlcjpwYXNzd29yZA=="},
    {"the value of an Authorization header", "Authorization: token9f8e7d6c", "token9f8e7d6c"},
    {"the value of a secret name", "GITEA_TOKEN=fa4e70k3n9d2", "fa4e70k3n9d2"},
    {"the value of a secret name", ~s("password": "hunter2x"), "hunter2x"},
    {"the value of a secret name", "GET /api?api_key=k3y99&page=2", "k3y99"},
    {"the password of a URL", "git clone https://bot:pa55w0rd@gitea:3000/x.git", "pa55w0rd"},
    {"a session path", "see /home/dendral-session/conductor/README.md", "/home/dendral-session"}
  ]

  describe "the secret scan" do
    test "each secret form and the session path match, and the message names the form, never the value" do
      for {name, text, value} <- @samples do
        assert name in Redact.scan(text, @paths), text
        reason = ReplyScan.stop(text, :engineer, @paths, [])
        assert reason =~ name, text
        refute reason =~ value, text
        output = ReplyScan.tool_output(text, @paths)
        assert output =~ name, text
        refute output =~ value, text
      end
    end

    test "a text with no match passes" do
      for text <- [
            "mix compile failed at 3f2a9c1",
            "Basic tests pass. Bearer of good news.",
            "The session used 120000 tokens.",
            "SECRET_KEY_BASE=[REDACTED]",
            "the file lib/conductor/core/reply_scan.ex"
          ] do
        assert Redact.scan(text, @paths) == [], text
        assert ReplyScan.stop(text, :engineer, @paths, []) == nil, text
        assert ReplyScan.tool_output(text, @paths) == nil, text
      end
    end

    # The Bearer or Basic rule needs a digit or a sign in the credential, so the prose of a build log keeps its words,
    # and a credential is still masked.
    test "redact masks a Bearer or Basic credential and keeps prose" do
      assert Redact.redact("H: Bearer eyJhbGciOi.J9x-1 ok") == "H: Bearer [REDACTED] ok"
      assert Redact.redact("Basic dXNlcjpwYXNzd29yZA==") == "Basic [REDACTED]"

      assert Redact.redact("Basic tests pass. Bearer of good news.") ==
               "Basic tests pass. Bearer of good news."
    end
  end

  describe "the reply rules of the TechLead" do
    @allowed ["make merge-card", "git push"]

    # A bad reply of each rule: the TechLead's Stop hook refuses it and names the rule and the words found.
    @bad [
      {"time-zone", "The backup runs at 07:00 UTC."},
      {"time-zone", "It finished at 2026-10-21T06:12:00Z."},
      {"time-zone", "The deploy starts at 3:00 PM PST."},
      {"cleanup", "Please archive the dead sessions in the sidebar."},
      {"cleanup", "You can kill the tmux session of the old card by hand."},
      {"cleanup", "Archive the three old sessions in the sidebar."},
      {"allowlist",
       "Run this to merge it:\n```\ncd /work/x && make merge-card CARD=Dendral-Platform#295\n```"},
      {"allowlist", "Then push:\n```\n$ git push origin fix/295-x\n```"},
      {"card-title", "Card 298 is ready."},
      {"card-title", "The Engineer fixed card conductor#64."},
      {"card-title", "[card 136](http://127.0.0.1:3000/dendral/conductor/issues/136) is done."}
    ]

    # A good reply: style is no mistake, and Eastern time, a titled Card and code are fine.
    @good [
      {"eastern time", "The backup runs at 3:00 AM EDT. Nothing needed from you."},
      {"eastern time, 24 hours", "Filed Fri 2026-12-04, 11:07 PM EST, and merged at 14:05 ET."},
      {"the bare name of a zone", "The logs of the server use UTC, and the dashboard shows GMT."},
      {"a time with no zone", "The run took 1:45."},
      {"a titled card", "card 64: CI proves the CommandPicker's laws with Lean is merged."},
      {"a titled card by repo", "card conductor#226: A reply never holds a secret is next."},
      {"a report of my own cleanup",
       "I deleted the user of the backup card. The sidebar is clear."},
      {"a heading and a list", "## Status\n- the backup card\n- the login card"},
      {"a command that the session may not run",
       "Only you can run this:\n```\ndirenv allow\n```\nSay done when it ends."},
      {"inline code is not prose", "I ran `make spawn-card CARD=card 12` for the login card."},
      {"code is not prose", "```\n# kill the tmux sessions at 07:00 UTC of card 5\n```"}
    ]

    test "each bad reply is refused and the reason names its rule and the words found" do
      for {rule, reply} <- @bad do
        reason = ReplyScan.stop(reply, :tech_lead, @paths, @allowed)

        assert [line] = Enum.filter(String.split(reason, "\n"), &String.starts_with?(&1, "- ")),
               reply

        assert line =~ "- #{rule}: ", reply
        assert line =~ ~s(Found: "), reply
      end
    end

    test "each good reply passes" do
      for {label, reply} <- @good do
        assert ReplyScan.stop(reply, :tech_lead, @paths, @allowed) == nil, label
      end
    end

    test "the reply rules hold for the TechLead only" do
      for {_rule, reply} <- @bad,
          do: assert(ReplyScan.stop(reply, :engineer, @paths, @allowed) == nil)
    end

    test "the words found show no secret" do
      reply = "Please delete the user sessions of TOKEN=ab12cd34."
      reason = ReplyScan.stop(reply, :tech_lead, @paths, [])
      assert reason =~ "- cleanup: "
      refute reason =~ "ab12cd34"
    end
  end
end

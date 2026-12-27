defmodule Conductor.Core.ReplyScanTest do
  # conductor#226: the scan of a reply and a tool output, as pure functions. Each secret form of
  # `Conductor.Core.Helpers.Redact` with a sample value matches, and its message names the form, never the value. Each
  # reply rule of the TechLead has a bad and a good reply, ported from the reply gate of the harness
  # (scripts/test-reply-gate.sh of the platform repo).
  use ExUnit.Case, async: true
  use ExUnitProperties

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
        %{reason: reason, rules: rules} = ReplyScan.stop(text, :engineer, @paths, [])
        assert name in rules, text
        assert reason =~ name, text
        refute reason =~ value, text
        %{reason: output, rules: ^rules} = ReplyScan.tool_output(text, @paths)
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
      {"card-title", "[card 136](http://127.0.0.1:3000/dendral/conductor/issues/136) is done."},
      {"sentence-length",
       "The scan reads each line of the reply and counts the words of each sentence so that the Owner " <>
         "reads a short reply fast and sees each wrong design early."},
      {"data-acts", "The Card waits in Review."}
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
      {"code acts", "The Command update_branch changed the Card."},
      {"data has a state", "The Card contains a Story. The file has 40 lines."},
      {"the Actor stands before the data", "The Engineer of the Card waits for an answer."},
      {"code is not prose", "```\n# kill the tmux sessions at 07:00 UTC of card 5\n```"}
    ]

    test "each bad reply is refused and the reason names its rule and the words found" do
      for {rule, reply} <- @bad do
        %{reason: reason, rules: rules} = ReplyScan.stop(reply, :tech_lead, @paths, @allowed)
        assert rules == [rule], reply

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

    test "a Card named with its title makes each later short name of the same number pass (conductor#448)" do
      for reply <- [
            "card 447: The Owner grants the move is ready. Card 447 needs one review. Then card 447 merges.",
            "card conductor#447: The Owner grants the move is ready. To start card 447, move it into Build.",
            "card 447: The Owner grants the move is ready. To start card conductor#447, move it into Build."
          ] do
        assert ReplyScan.stop(reply, :tech_lead, @paths, []) == nil, reply
      end
    end

    test "a short name passes only after a full name of the same number (conductor#448)" do
      for {reply, found} <- [
            {"Card 447 is next. card 447: The Owner grants the move is ready.", "Card 447"},
            {"card 446: The board shows each Stop is done. To start card 447, move it in.",
             "card 447"}
          ] do
        %{reason: reason} = ReplyScan.stop(reply, :tech_lead, @paths, [])
        assert reason =~ "- card-title: ", reply
        assert reason =~ ~s(Found: "#{found}"), reply
      end
    end

    test "the hook names each place in which data acts, once (conductor#786)" do
      reply = "The Card waits in Review.\nThe file holds a list.\nThe Card waits again."
      %{reason: reason, rules: rules} = ReplyScan.stop(reply, :tech_lead, @paths, [])
      assert rules == ["data-acts"]
      assert reason =~ "Code and people act. Data contains, is or has."
      assert reason =~ ~s(Found: "The Card waits", "The file holds".)
    end

    test "the words found show no secret" do
      reply = "Please delete the user sessions of TOKEN=ab12cd34."
      %{reason: reason} = ReplyScan.stop(reply, :tech_lead, @paths, [])
      assert reason =~ "- cleanup: "
      refute reason =~ "ab12cd34"
    end
  end

  describe "the sentence-length rule of the TechLead (conductor#540)" do
    # n words of prose, with no full stop.
    defp words(n), do: 1..n |> Enum.map_join(" ", &"w#{&1}")

    defp scan_length(reply), do: ReplyScan.stop(reply, :tech_lead, @paths, [])

    test "a prose sentence of 26 words is refused, also in a list item, and the reason quotes its start" do
      for reply <- [
            words(26) <> ".",
            "Short first. " <> words(26) <> "? Short last.",
            "## Status\n\n- the login card\n- " <> words(26) <> "\n- the backup card"
          ] do
        %{reason: reason} = scan_length(reply)
        assert reason =~ "- sentence-length: ", reply
        assert reason =~ ~s(Found: "w1 w2 w3), reply
      end
    end

    test "a sentence of 25 words passes, and a line break or a full stop ends a sentence" do
      for reply <- [
            words(25) <> ".",
            words(20) <> ". " <> words(20) <> "!",
            "- " <> words(20) <> "\n- " <> words(20),
            "## " <> words(20) <> "\n" <> words(20)
          ] do
        assert scan_length(reply) == nil, reply
      end
    end

    test "code, inline code, table rows, links and URLs never count" do
      for reply <- [
            "Run this:\n```\n" <> words(40) <> "\n```",
            "I ran `" <> words(40) <> "` and it passed.",
            "| Step | Note |\n| --- | --- |\n| 1 | " <> words(40) <> " |",
            words(20) <> " [" <> words(20) <> "](https://git.dendral.net/x) now.",
            words(20) <>
              " https://git.dendral.net/" <> String.replace(words(20), " ", "/") <> " now.",
            words(23) <> " - - — 1."
          ] do
        assert scan_length(reply) == nil, reply
      end
    end

    test "the rule holds for the TechLead only" do
      assert ReplyScan.stop(words(30), :engineer, @paths, []) == nil
    end
  end

  # The Rule "The Stop hook and the measure use the same rules" (conductor#596).
  describe "the count of the measure" do
    defp count(text), do: ReplyScan.legibility(text)

    test "Zero: a text with no word has no sentence" do
      for text <- ["", "\n\n", "---", "```sh\nls -la\n```", "| a | b |"],
          do: assert(count(text) == %{sentences: 0, breaks: 0}, inspect(text))
    end

    test "Many: each long sentence and each Card with no title is one break" do
      text = "#{words(26)}. Card 5 is next.\n- #{words(30)}\n- card 5 waits for card 6"
      assert count(text) == %{sentences: 4, breaks: 5}
    end

    test "Boundaries: 25 words are no break, and 26 are one" do
      assert count(words(25) <> ".") == %{sentences: 1, breaks: 0}
      assert count(words(26) <> ".") == %{sentences: 1, breaks: 1}
    end

    test "a Card named with its title makes each later short name pass, also in a scenario" do
      text = "card 5: The title. Then card 5.\n```gherkin\nGiven card 5 is done\n```"
      assert count(text) == %{sentences: 3, breaks: 0}
    end

    test "a fence marked gherkin is prose, without its inline code, and each other fence is code" do
      for {fence, breaks} <- [{"gherkin", 1}, {"Gherkin", 1}, {" gherkin", 1}, {"sh", 0}, {"", 0}] do
        assert count("```#{fence}\nThen #{words(29)}\n```").breaks == breaks, fence
      end

      assert count("```gherkin\nThen `#{words(40)}` runs\n```") == %{sentences: 1, breaks: 0}
    end

    # The hook and `legibility/1` can differ only when the code defines a rule twice.
    test "lib/ defines each of the two rules in one place" do
      code = Enum.map_join(Path.wildcard("lib/**/*.ex"), "\n", &File.read!/1)

      for definition <- [
            ~s({"card-title", ),
            ~s({"sentence-length", ),
            "defp untitled_cards(",
            "defp long_sentences(",
            "@max_words 25"
          ],
          do: assert(length(String.split(code, definition)) == 2, definition)
    end

    property "each break of the two rules that the Stop hook refuses is a break of the count" do
      line =
        one_of([
          map(integer(1..40), &(words(&1) <> ".")),
          map(integer(1..3), &"Card #{&1} is next."),
          map(integer(1..3), &"card #{&1}: The title of the Card."),
          member_of(["```", "```sh", "```gherkin", "", "| card 1 | cell |", "- `card 2`"])
        ])

      check all(lines <- list_of(line, max_length: 12)) do
        text = Enum.join(lines, "\n")
        refused = ReplyScan.stop(text, :tech_lead, [], []) || %{rules: []}
        kept = Enum.filter(refused.rules, &(&1 in ["card-title", "sentence-length"]))
        assert count(text).breaks >= length(kept), text

        # With no fence, the hook and `legibility/1` read the same prose, so the two functions agree on each text.
        if not String.contains?(text, "```"),
          do: assert(count(text).breaks > 0 == (kept != []), text)
      end
    end
  end

  describe "the checked rule of the TechLead (conductor#310, conductor#539)" do
    @file_text "line one\n  defp   reply_rules(reply, allowed) do\nline three\n"
    @files %{{"conductor", "lib/x.ex"} => @file_text, {"handoff", "note.md"} => nil}
    @proposal "I propose a fix: one list of rules."

    defp scan(reply, files \\ @files), do: ReplyScan.stop(reply, :tech_lead, [], [], files)

    test "a proposal whose quotes are at their lines passes, with backticks, bold and spaces folded" do
      for line <- [
            ~s(Checked: conductor/lib/x.ex:2 "defp reply_rules"),
            ~s(**Checked:** `conductor/lib/x.ex:2` "defp reply_rules(reply,"; conductor/lib/x.ex:1 "line one"),
            ~s(Checked: `conductor/lib/x.ex:2 "defp reply_rules"`)
          ] do
        assert scan(@proposal <> "\n\n" <> line <> "\n") == nil, line
      end
    end

    test "cited names each file of a closing Checked line once, and none for a reply that proposes nothing" do
      reply =
        ~s(#{@proposal}\n\nChecked: conductor/lib/x.ex:1 "a"; conductor/lib/x.ex:2 "b"; https://x.org/y "z"\n)

      assert ReplyScan.cited(reply, :tech_lead) == [{"conductor", "lib/x.ex"}]
      assert ReplyScan.cited(~s(All done.\nChecked: conductor/lib/x.ex:1 "a"), :tech_lead) == []
      assert ReplyScan.cited(reply, :engineer) == []
    end

    test "each wrong item gets its own line, and the reason names it" do
      reply =
        ~s(#{@proposal}\n\nChecked: conductor/lib/x.ex:3 "defp"; conductor/lib/x.ex:9 "x"; handoff/note.md:1 "y"; ) <>
          ~s(https://x.org/a "z")

      %{reason: reason, rules: rules} = scan(reply)
      # Four wrong items break one rule.
      assert rules == ["checked"]

      assert reason =~
               ~s(conductor/lib/x.ex:3 "defp": line 3 of conductor/lib/x.ex at master does not hold)

      assert reason =~ ~s(conductor/lib/x.ex:9 "x": line 9)
      assert reason =~ ~s(handoff/note.md:1 "y" is not a line of a file of a repo)
      assert reason =~ ~s(https://x.org/a "z" is not a line of a file of a repo)
    end

    test "an item whose file was not read passes" do
      assert scan(~s(#{@proposal}\nChecked: other/lib/y.ex:1 "q")) == nil
    end

    test "a Checked line with no item is refused" do
      assert scan(@proposal <> "\nChecked:").reason =~ "the Checked line names no item"
    end

    test "only the last non-blank line counts as the Checked line" do
      checked = ~s(Checked: conductor/lib/x.ex:2 "defp reply_rules")

      for reply <- [
            @proposal,
            checked <> "\n\n" <> @proposal,
            @proposal <> "\n" <> checked <> "\nThat is all."
          ] do
        assert scan(reply).reason =~ "does not end with a Checked line", reply
      end
    end

    test "a word of a proposal in code, or a status word, needs no Checked line" do
      for reply <- [
            "The Engineer fixed the scan, and CI passed.",
            "Run `mix fix` to see it.",
            "The prefix of the path is new."
          ] do
        assert scan(reply) == nil, reply
      end
    end

    test "each word of a proposal needs a Checked line" do
      for word <- ~w(fix propose proposal recommend recommendation suggest suggestion) do
        assert scan("My #{word} is short.").reason =~ "- checked: ", word
      end
    end
  end
end

defmodule Conductor.Core.ReplyScan do
  @moduledoc """
  The scan of a session's reply and of its tool output (conductor#226), as pure functions. The Stop and the
  PostToolUse hook of each session send their input to the API (`Conductor.Inputs.API.OutputScanRoute`), which asks
  this module. The Stop hook runs after the Owner sees the reply: a refusal makes the session write the reply again, so
  the Owner reads a reply that keeps the rules next, and the session learns the rule it broke.

  **The secret scan.** A reply or a tool output that holds a secret form of `Conductor.Core.Helpers.Redact`, or a
  session path, gets a message that names each form found, never its value.

  **The reply rules of the TechLead.** A reply of the TechLead also must keep the reply rules of the Owner, which the
  harness gate kept before (`reply-rules.txt` of the platform repo). Each rule reads the prose of the reply: the reply
  without its fenced code blocks and its inline code, so a command in code never counts as prose.

  - `time-zone`: a clock time with a zone that is not Eastern (`07:00 UTC`, `06:12:00Z`, `3:00 PM PST`). The bare
    name of a zone, as in "the logs use UTC", is no time.
  - `cleanup`: a cleanup by hand that the reply asks of the Owner: to archive, kill, clear, close, delete or remove
    sessions, users, tmux or processes.
  - `allowlist`: a line of a code block that starts with a command that the session's own settings allow: the session
    runs it itself.
  - `card-title` (conductor#448): a Card named by its number with no title: `card <n>` not followed by `:` and the
    title, when no earlier mention of the same reply named card `<n>` with its title. The Owner sees the title of each
    Card once per reply, so the reply can then call it `card <n>`. A Card of another repo with the same number counts
    as the same Card.
  - `checked` (conductor#310, conductor#539): a reply that proposes a fix, as its prose holds a word of `@proposes`,
    ends with a line `Checked: <item>; <item>`, its last non-blank line, so the Owner reads the answer first. Each
    item is `<repo>/<path>:<line> "<short quote>"`, read from the raw reply, since the prose drops inline code.
    `cited/2` names the file of each item; the caller reads each at master and hands the lines to `stop/5`, so this
    module stays pure. The rule refuses a proposal with no closing `Checked:` line, an item
    that is not a file of a repo (a vault note, a link), and an item whose quote is not in its line, with spaces
    folded. It proves that the cited line exists and holds the quote, not that the session understood it.
  - `sentence-length` (conductor#540): a prose sentence of more than 25 words, the limit of the communication guide.
    A table row, a link and a bare URL never count. A line break ends a sentence, so each list item and each heading
    is a sentence of its own.
  - `data-acts` (conductor#786): a place in which data acts, as `Conductor.Core.DataActs` finds it. The hook
    names each place in the reason.

  **The count of the measure** (conductor#596). `legibility/1` counts the sentences of any text, and each break of
  `card-title` and `sentence-length` in it, for the measure "Rule breaks per 100 sentences". It calls the same
  functions as the Stop hook, so the code has one set of rules. The hook refuses a reply for the first break.
  `legibility/1` counts each break, and it reads the scenarios of a Card as prose too.

  No other style (lists, headings, where the answer stands) counts: `reply_rules/2` says why. The hook refuses a reply once per turn: a reply written again after a
  refusal (`stop_hook_active`) goes to the Owner as it is.
  """

  alias Conductor.Core.DataActs
  alias Conductor.Core.Helpers.Prose
  alias Conductor.Core.Helpers.Redact

  @eastern ~w(EST EDT ET)

  # The most words of a prose sentence (conductor#540), as the communication guide sets for a description.
  @max_words 25

  # A clock time, then a zone: Z, an offset, UTC or GMT, or a zone abbreviation that ends in T (PST, CET, EST).
  @time ~r/(?<!\d)\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?\s?(?:[AaPp]\.?[Mm]\.?\s?)?(Z|[+-]\d{2}:?\d{2}|(?:UTC|GMT)(?:[+-]\d{1,2})?|[A-Z]{1,4}T)\b/

  @cleanup ~r/(\b(you|please)\b[^.?!\n]{0,40}|^\s*)\b(archive|kill|clear|close|delete|remove|clean ?up)\b[^.?!\n]{0,40}\b(sessions?|sidebar|users?|tmux|process(es)?)\b/im

  # A Card named by its number: the number, then a `:` when a title follows.
  @card ~r/\bcard\s+(?:[\w.-]+\/)?(?:[\w.-]+#)?(\d+)\b(\s*:)?/i

  # The words of a reply that proposes a fix (conductor#310). "fixed" and "fixes" are left out: a status reply says what
  # an Engineer fixed.
  @proposes ~r/\b(fix|propose|proposal|recommend|recommendation|suggest|suggestion)\b/i

  # The closing Checked line, maybe in bold; and one item of it.
  @checked ~r/\A[*_ ]*Checked:[*_]*[ \t]*(.*)\z/
  @item ~r/\A([\w.-]+)\/([^\s:"]+):(\d+)\s+"([^"]+)"\z/

  @typedoc """
  The text of each file that a `Checked:` line cites, read at master, by its repo and path: nil for no file of a repo.
  A file that the caller could not read has no key, and its items pass.
  """
  @type files :: %{{String.t(), String.t()} => String.t() | nil}

  @typedoc """
  What the scan found: the reason that the hook gives to the session, and the name of each rule that the text broke,
  once each (conductor#761). A name never holds a part of the text.
  """
  @type found :: %{reason: String.t(), rules: [String.t()]}

  @doc ~S"""
  What the Stop hook found in `reply`, a reply of a session of `role`, which it refuses; nil when it keeps every rule.
  `session_paths` are the paths that no reply shows; `allowed` are the command prefixes that the session's settings
  allow (used for the TechLead only).

      iex> Conductor.Core.ReplyScan.stop("All done.", :engineer, ["/home/s"], [])
      nil
      iex> found = Conductor.Core.ReplyScan.stop("Set API_TOKEN=x9y8z7.", :engineer, ["/home/s"], [])
      iex> found.reason =~ "the reply holds the value of a secret name"
      true
      iex> found.rules
      ["the value of a secret name"]
  """
  @spec stop(String.t(), atom(), [String.t()], [String.t()], files()) :: found() | nil
  def stop(reply, role, session_paths, allowed, files \\ %{}) do
    secrets =
      for form <- Redact.scan(reply, session_paths),
          do: {form, "- secret scan: the reply holds #{form}."}

    found = secrets ++ rule_lines(role, reply, allowed, files)

    if found != [] do
      {rules, lines} = Enum.unzip(found)

      reason =
        Enum.join(
          [
            "The Stop hook of Conductor refused this reply (conductor#226). The Owner may have read it already. " <>
              "Write it again without these, then end the turn:"
            | lines
          ],
          "\n"
        )

      %{reason: reason, rules: Enum.uniq(rules)}
    end
  end

  @doc ~S"""
  The files that the `checked` rule needs read for `reply`, a reply of a session of `role`, each `{repo, path}`: the
  file of each item of the closing `Checked:` line of a TechLead reply that proposes a fix. None for any other reply.

      iex> Conductor.Core.ReplyScan.cited(~s(I propose a fix.\nChecked: conductor/lib/x.ex:3 "def x"), :tech_lead)
      [{"conductor", "lib/x.ex"}]
      iex> Conductor.Core.ReplyScan.cited("All done.", :tech_lead)
      []
  """
  @spec cited(String.t(), atom()) :: [{String.t(), String.t()}]
  def cited(reply, :tech_lead) do
    with true <- proposes(reply) != nil,
         {:ok, items} <- checked_items(reply) do
      items |> Enum.flat_map(&item_file/1) |> Enum.uniq()
    else
      _none -> []
    end
  end

  def cited(_reply, _role), do: []

  @doc ~S"""
  What the PostToolUse hook found in the tool output `text`: a secret form or a session path, which the session must not
  show the Owner. nil for an output with none.

      iex> Conductor.Core.ReplyScan.tool_output("/home/s/x.ex", ["/home/s"]).rules
      ["a session path"]
      iex> Conductor.Core.ReplyScan.tool_output("ok", ["/home/s"])
      nil
  """
  @spec tool_output(String.t(), [String.t()]) :: found() | nil
  def tool_output(text, session_paths) do
    case Redact.scan(text, session_paths) do
      [] ->
        nil

      found ->
        reason =
          "This tool output holds #{Enum.join(found, ", ")} (conductor#226). Never show it to the Owner: " <>
            "leave the secret out of each reply, and give a file as a link or a path relative to its repo."

        %{reason: reason, rules: found}
    end
  end

  @doc ~S"""
  How many sentences `text` has, and how many times its writer broke `card-title` or `sentence-length`
  (conductor#596). A fence marked `gherkin` is prose here, and each other fence is code. The function reads the
  scenarios after the other prose. So it counts each break that the Stop hook refuses, also when the writer names the
  same Card with its title in a scenario.

      iex> Conductor.Core.ReplyScan.legibility("The scan is done. Card 5 is next, then card 6.")
      %{sentences: 2, breaks: 2}
      iex> Conductor.Core.ReplyScan.legibility("")
      %{sentences: 0, breaks: 0}
  """
  @spec legibility(String.t()) :: %{sentences: non_neg_integer(), breaks: non_neg_integer()}
  def legibility(text) do
    {prose, _code} = Prose.split(text)
    prose = prose <> "\n" <> Prose.gherkin(text)

    %{
      sentences: length(sentences(prose)),
      breaks: length(untitled_cards(prose)) + length(long_sentences(prose))
    }
  end

  # Each reply rule that `reply` breaks, in order: its name and the words found. `allowed` are the command prefixes
  # that the session may run.
  #
  # `sentence-length` (conductor#540) and `data-acts` (conductor#786) are the style rules here. With a word count
  # and a word list, the hook gives the same answer for the same reply each time. For the other style rules of the
  # communication guide, such as "the first sentence gives the answer", a reader must judge. Plain code cannot judge
  # them. A model would spend time and tokens on each reply, and could refuse a good reply. The Owner judges those by
  # reading.
  defp reply_rules(reply, allowed) do
    {prose, code} = Prose.split(reply)

    [
      {"time-zone", time(prose)},
      {"cleanup", first(@cleanup, prose)},
      {"allowlist", allowed_command(code, allowed)},
      {"card-title", List.first(untitled_cards(prose))},
      {"sentence-length", List.first(long_sentences(prose))},
      {"data-acts", data_acts(reply)}
    ]
    |> Enum.filter(fn {_rule, found} -> found end)
  end

  @messages %{
    "time-zone" =>
      "the reply shows a time not in Eastern. Give each time in Eastern (EST or EDT).",
    "cleanup" =>
      "the reply asks the Owner to clean up a session or a user by hand. Do the cleanup, or name the Card that does it.",
    "allowlist" =>
      "the reply hands the Owner a command that the session's own settings allow it to run. Run it, then say what changed.",
    "card-title" =>
      "the reply names a Card by its number alone. Write \"card <number>: <Title>\".",
    "sentence-length" =>
      "the reply has a prose sentence of more than #{@max_words} words. Split it into sentences of at most #{@max_words} words.",
    "data-acts" =>
      "data acts in the reply. Code and people act. Data contains, is or has. Name the code or the person that acts."
  }

  # Each rule that `reply` breaks, with its line of the reason: the rule `checked` can have more than one line.
  defp rule_lines(:tech_lead, reply, allowed, files) do
    for(
      {rule, found} <- reply_rules(reply, allowed),
      do: {rule, "- #{rule}: #{@messages[rule]} Found: #{quoted(found)}."}
    ) ++ for(line <- checked_lines(reply, files), do: {"checked", line})
  end

  defp rule_lines(_role, _reply, _allowed, _files), do: []

  # The words found, in quotation marks: one text, or a list of them.
  defp quoted(found), do: found |> List.wrap() |> Enum.map_join(", ", &~s("#{shown(&1)}"))

  defp shown(found), do: found |> Redact.redact() |> String.slice(0, 80)

  # The lines of the `checked` rule (conductor#310): none for a reply that proposes no fix.
  defp checked_lines(reply, files) do
    case {proposes(reply), checked_items(reply)} do
      {nil, _items} ->
        []

      {word, :none} ->
        [
          ~s(- checked: the reply proposes a fix and does not end with a Checked line. Make its last line ) <>
            ~s(`Checked: <repo>/<path>:<line> "<short quote>"`, with one item for each line of a file that you ) <>
            ~s(read, split by `;`. Found: "#{shown(word)}".)
        ]

      {_word, {:ok, []}} ->
        ["- checked: the Checked line names no item. Name each line of a file that you read."]

      {_word, {:ok, items}} ->
        Enum.flat_map(items, &item_line(&1, files))
    end
  end

  # The word of `@proposes` in the prose of `reply`, or nil.
  defp proposes(reply) do
    {prose, _code} = Prose.split(reply)
    first(@proposes, prose)
  end

  # The items of the last non-blank line of `reply`, when it is a Checked line: each as written, with no backticks.
  defp checked_items(reply) do
    line = reply |> String.trim_trailing() |> String.split("\n") |> List.last()

    case Regex.run(@checked, String.trim_trailing(line)) do
      [_line, items] ->
        {:ok,
         items
         |> String.replace("`", "")
         |> String.split(";")
         |> Enum.map(&String.trim/1)
         |> Enum.reject(&(&1 == ""))}

      nil ->
        :none
    end
  end

  defp item_file(item) do
    case Regex.run(@item, item) do
      [_item, repo, path, _line, _quote] -> [{repo, path}]
      nil -> []
    end
  end

  # The message of one item, or none when its quote is in its line, or when its file was not read.
  defp item_line(item, files) do
    with [_item, repo, path, number, quote] <- Regex.run(@item, item),
         {:ok, text} when is_binary(text) <- Map.fetch(files, {repo, path}) do
      if at_line?(text, String.to_integer(number), quote),
        do: [],
        else: [not_at_line(item, repo, path, number, quote)]
    else
      :error -> []
      _no_file -> [no_repo_file(item)]
    end
  end

  # Whether line `number` of `text` holds `quote`, with spaces folded.
  defp at_line?(text, number, quote) do
    line = text |> String.split("\n") |> Enum.at(number - 1, "")
    String.contains?(fold(line), fold(quote))
  end

  defp not_at_line(item, repo, path, number, quote),
    do:
      ~s(- checked: #{shown(item)}: line #{number} of #{repo}/#{path} at master does not hold ) <>
        ~s("#{shown(quote)}". Read the line again, and quote it as it is.)

  defp no_repo_file(item),
    do:
      ~s(- checked: #{shown(item)} is not a line of a file of a repo: each item names a file of a repo, as ) <>
        ~s(`<repo>/<path>:<line> "<short quote>"`, read at master. A vault note or a link is no repo file.)

  defp fold(text), do: text |> String.replace(~r/\s+/u, " ") |> String.trim()

  defp time(prose) do
    @time
    |> Regex.scan(prose)
    |> Enum.find_value(fn [found, zone] -> if zone not in @eastern, do: found end)
  end

  defp first(regex, prose) do
    case Regex.run(regex, prose) do
      [found | _groups] -> String.trim(found)
      nil -> nil
    end
  end

  # Each mention of a Card by its number alone, when the writer did not name the same number with its title before.
  defp untitled_cards(prose) do
    {found, _titled} =
      @card
      |> Regex.scan(prose)
      |> Enum.flat_map_reduce(MapSet.new(), fn
        [_found, number, _colon], titled -> {[], MapSet.put(titled, number)}
        [found, number], titled -> {if(number in titled, do: [], else: [found]), titled}
      end)

    Enum.map(found, &String.trim/1)
  end

  # Each prose sentence of more than `@max_words` words.
  defp long_sentences(prose), do: prose |> sentences() |> Enum.filter(&(words(&1) > @max_words))

  # Each prose sentence with a word, without its links, its URLs and the mark of a list item, a heading or a quote.
  # The function leaves out each table row.
  defp sentences(prose) do
    prose
    |> String.split("\n")
    |> Enum.reject(&(&1 =~ ~r/^\s*\|/))
    |> Enum.map(&String.replace(&1, ~r/^\s*(?:(?:[-*+>]|\d+[.)]|#+)\s+)*/, ""))
    |> Enum.map(&String.replace(&1, ~r/!?\[[^\]\n]*\]\([^)\n]*\)|<?https?:\/\/[^\s>]+>?/, ""))
    |> Enum.flat_map(&String.split(&1, ~r/(?<=[.!?])\s+/))
    |> Enum.map(&String.trim/1)
    |> Enum.filter(&(words(&1) > 0))
  end

  # The words of `sentence`: each part between spaces with a letter or a digit, so a dash or a list mark is no word.
  defp words(sentence), do: sentence |> String.split() |> Enum.count(&(&1 =~ ~r/[\p{L}\p{N}]/u))

  # Each place in which data acts, once: the hook refuses a reply once per turn, so it names them all at once.
  defp data_acts(reply) do
    case DataActs.find(reply) do
      [] -> nil
      places -> places |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    end
  end

  # The first line of code that starts with an allowed prefix, after a `$ ` prompt or a `cd <dir> && `.
  defp allowed_command(code, allowed) do
    Enum.find_value(code, fn line ->
      command = Regex.replace(~r/^[ \t]*(\$[ \t]+)?(cd [^ ]+ && )?/, line, "")

      if Enum.any?(allowed, &(&1 != "" and String.starts_with?(command, &1))),
        do: String.trim(command)
    end)
  end
end

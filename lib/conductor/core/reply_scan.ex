defmodule Conductor.Core.ReplyScan do
  @moduledoc """
  The scan of a session's reply and of its tool output before the Owner sees them (conductor#226), as pure functions.
  The Stop and the PostToolUse hook of each session send their input to the API (`Conductor.Inputs.API.OutputScanRoute`),
  which asks this module.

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
  - `card-title`: a Card named by its number with no title: `card <n>` not followed by `:` and the title.

  Style (length, lists, headings) never counts. The hook refuses a reply once per turn: a reply written again after a
  refusal (`stop_hook_active`) goes to the Owner as it is.
  """

  alias Conductor.Core.Helpers.Redact

  @eastern ~w(EST EDT ET)

  # A clock time, then a zone: Z, an offset, UTC or GMT, or a zone abbreviation that ends in T (PST, CET, EST).
  @time ~r/(?<!\d)\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?\s?(?:[AaPp]\.?[Mm]\.?\s?)?(Z|[+-]\d{2}:?\d{2}|(?:UTC|GMT)(?:[+-]\d{1,2})?|[A-Z]{1,4}T)\b/

  @cleanup ~r/(\b(you|please)\b[^.?!\n]{0,40}|^\s*)\b(archive|kill|clear|close|delete|remove|clean ?up)\b[^.?!\n]{0,40}\b(sessions?|sidebar|users?|tmux|process(es)?)\b/im

  @card ~r/\bcard\s+(?:[\w.-]+\/)?(?:[\w.-]+#)?\d+\b(?!\s*:)/i

  @doc ~S"""
  The reason that the Stop hook gives to refuse `reply`, a reply of a session of `role`; nil when it keeps every rule.
  `session_paths` are the paths that no reply shows; `allowed` are the command prefixes that the session's settings
  allow (used for the TechLead only).

      iex> Conductor.Core.ReplyScan.stop("All done.", :engineer, ["/home/s"], [])
      nil
      iex> Conductor.Core.ReplyScan.stop("Set API_TOKEN=x9y8z7.", :engineer, ["/home/s"], []) =~ "the value of a secret name"
      true
  """
  @spec stop(String.t(), atom(), [String.t()], [String.t()]) :: String.t() | nil
  def stop(reply, role, session_paths, allowed) do
    found =
      Enum.map(Redact.scan(reply, session_paths), &"- secret scan: the reply holds #{&1}.") ++
        rule_lines(role, reply, allowed)

    if found != [] do
      Enum.join(
        [
          "The Stop hook of Conductor refused this reply before the Owner saw it (conductor#226). Write it " <>
            "again without these, then end the turn:"
          | found
        ],
        "\n"
      )
    end
  end

  @doc ~S"""
  The reason that the PostToolUse hook gives to the session for the tool output `text`: it holds a secret form or a
  session path, which the session must not show the Owner. nil for an output with none.

      iex> Conductor.Core.ReplyScan.tool_output("/home/s/x.ex", ["/home/s"]) =~ "a session path"
      true
      iex> Conductor.Core.ReplyScan.tool_output("ok", ["/home/s"])
      nil
  """
  @spec tool_output(String.t(), [String.t()]) :: String.t() | nil
  def tool_output(text, session_paths) do
    case Redact.scan(text, session_paths) do
      [] ->
        nil

      found ->
        "This tool output holds #{Enum.join(found, ", ")} (conductor#226). Never show it to the Owner: " <>
          "leave the secret out of each reply, and give a file as a link or a path relative to its repo."
    end
  end

  # Each reply rule that `reply` breaks, in order: its name and the words found. `allowed` are the command prefixes
  # that the session may run.
  defp reply_rules(reply, allowed) do
    {prose, code} = split(reply)

    [
      {"time-zone", time(prose)},
      {"cleanup", first(@cleanup, prose)},
      {"allowlist", allowed_command(code, allowed)},
      {"card-title", first(@card, prose)}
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
      "the reply names a Card by its number alone. Write \"card <number>: <Title>\"."
  }

  defp rule_lines(:tech_lead, reply, allowed) do
    for {rule, found} <- reply_rules(reply, allowed),
        do:
          ~s(- #{rule}: #{@messages[rule]} Found: "#{found |> Redact.redact() |> String.slice(0, 80)}".)
  end

  defp rule_lines(_role, _reply, _allowed), do: []

  # The prose of a reply, without its fenced code blocks and inline code; and the lines inside the fences.
  defp split(reply) do
    {prose, code, _in_fence} =
      reply
      |> String.split("\n")
      |> Enum.reduce({[], [], false}, fn line, {prose, code, fence} ->
        cond do
          line =~ ~r/^\s*(```|~~~)/ -> {prose, code, not fence}
          fence -> {prose, [line | code], fence}
          true -> {[line | prose], code, fence}
        end
      end)

    {prose |> Enum.reverse() |> Enum.join("\n") |> String.replace(~r/`[^`\n]*`/, ""),
     Enum.reverse(code)}
  end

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

  # The first line of code that starts with an allowed prefix, after a `$ ` prompt or a `cd <dir> && `.
  defp allowed_command(code, allowed) do
    Enum.find_value(code, fn line ->
      command = Regex.replace(~r/^[ \t]*(\$[ \t]+)?(cd [^ ]+ && )?/, line, "")

      if Enum.any?(allowed, &(&1 != "" and String.starts_with?(command, &1))),
        do: String.trim(command)
    end)
  end
end

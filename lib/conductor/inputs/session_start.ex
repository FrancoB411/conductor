defmodule Conductor.Inputs.SessionStart do
  @moduledoc """
  The text that each TechLead session gets at its start (conductor#204; guides/architecture/card-lifecycle.md, "Run a
  Check again"): the prompt `priv/prompts/tech_lead/session_start.md`, which names the Command `run_check_again`, with
  the name of each Check that the TechLead can run again, read from the Check modules
  (`Conductor.Core.Facts.RunAgain.names/0`). So a new Check shows in the list with no edit of the prompt.

  The text also names the Command `restart_engineer` (conductor#212), with the models and the tools of the config
  (`Conductor.Inputs.EngineerChoice`). It names each Command as an MCP tool of the session, and no route of the API
  (conductor#311); `tool/1` gives the text of each tool.

  The prompt starts with the homework rule, then the slot `{{guide}}` (conductor#310, conductor#595): three parts of
  dendral/guides at master, which this module reads through the GitHost at each start. These are the communication
  style guide, the ubiquitous language guide, and the section "Know the Why First" of `how-we-work.md`, which
  `Conductor.Core.CodeReview.Checklist.section/2` cuts. Then one line links Conductor's own term list, from the prompt
  `priv/prompts/guides/terms.md`. The TechLead runs in its own folder, not in a clone of a repo, so no project hook
  gives it the guides. A part that the GitHost does not give becomes one line that names its file. When the reads take
  longer than 1 second, or when the parts would make the text reach 9,500 characters, one line that names the three
  files takes the place of the parts: Claude Code keeps a hook's output up to 10,000 characters only.

  `reminder/0` is the short text that each line of the Owner gets, from `priv/prompts/tech_lead/reminder.md`.

  Each session gets its task back at each start, restart, `/clear` and compaction (conductor#81). The TechLead's text
  names its newest hand-off, the file that `restart_tech_lead` names (`AISession.newest_handoff/0`), and the line that
  names the tool `to_do`. An Engineer's text, `engineer/1`, is `priv/prompts/engineer/session_start.md` with the first
  prompt of its Card and the guides. A subagent's text, `subagent/0`, is `priv/prompts/subagent/start.md` with the
  guides.
  Each text keeps the same 9,500-character limit and the same one-line fallback.
  """

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CodeReview.Checklist
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Inputs.EngineerChoice
  alias Conductor.Prompts

  @guides_repo "guides"
  # Each part of the guides that each start text holds: a file of dendral/guides, and the anchor of its one section, or
  # nil for the whole file.
  @parts [
    {"communication-style-guide.md", nil},
    {"ubiquitous-language.md", nil},
    {"how-we-work.md", "know-the-why-first-and-use-it-to-measure-the-how"}
  ]
  # Conductor's own term list, in dendral/conductor.
  @term_list "guides/ubiquitous-language.md"
  @limit 9_500
  @wait 1_000

  @doc """
  The text of the MCP tool `name` that a session reads (conductor#311): the prompt `priv/prompts/tools/<name>.md`. Its
  name is the name of a tool of `Conductor.Inputs.API.Tools`, never text of a request.
  """
  @spec tool(String.t()) :: String.t()
  def tool(name), do: Prompts.fill("tools/" <> name, [])

  @doc "The text of the start of a TechLead session."
  @spec text() :: String.t()
  def text do
    handoff =
      case AISession.newest_handoff() do
        nil -> "none, as your hand-off folder holds no file yet"
        path -> "`" <> path <> "`"
      end

    within(&fill(&1, handoff))
  end

  @doc """
  The text of the start of the session of the Engineer of `card` (`<repo>#<n>`), also after a `/clear` or a
  compaction (conductor#81): its first prompt with its Card, then the guides.
  """
  @spec engineer(String.t()) :: String.t()
  def engineer(card),
    do:
      within(
        &Prompts.fill("engineer/session_start", first: AISession.first_prompt(card), guide: &1)
      )

  @doc "The text of the start of a subagent of the TechLead or of an Engineer (conductor#81): the guides."
  @spec subagent() :: String.t()
  def subagent, do: within(&Prompts.fill("subagent/start", guide: &1))

  # The text that `fill` makes with the guides; with the line that names them when the guides make it too long.
  defp within(fill) do
    full = fill.(guide())
    if String.length(full) < @limit, do: full, else: fill.(no_guide())
  end

  @doc """
  The reminder that each line of the Owner in the TechLead's chat gets as context (conductor#310): the detail levels of
  the communication style guide, from the prompt `priv/prompts/tech_lead/reminder.md`.
  """
  @spec reminder() :: String.t()
  def reminder, do: Prompts.fill("tech_lead/reminder", [])

  defp fill(guide, handoff),
    do:
      Prompts.fill("tech_lead/session_start",
        guide: guide,
        handoff: handoff,
        checks: Enum.map_join(RunAgain.names(), "\n", &("- `" <> &1 <> "`")),
        models: names(EngineerChoice.models()),
        tools: names(EngineerChoice.tools())
      )

  # The hook script waits a few seconds for the API, so the reads of the parts wait `@wait` ms at most, in one task.
  defp guide do
    task = Task.async(fn -> Enum.map_join(@parts, "\n\n", &read_part/1) end)

    case Task.yield(task, @wait) || Task.shutdown(task, :brutal_kill) do
      {:ok, parts} -> parts <> "\n\n" <> terms()
      _late -> no_guide()
    end
  end

  # The Gitea Adapter raises when Gitea does not answer; the start text then holds the line that names the part.
  defp read_part({file, anchor} = part) do
    case GitHost.file(@guides_repo, "master", file) do
      {:ok, %{text: text}} when text != "" -> cut(text, anchor) || missing(part)
      _none -> missing(part)
    end
  rescue
    _error -> missing(part)
  catch
    :exit, _reason -> missing(part)
  end

  defp cut(text, nil), do: String.trim(text)
  defp cut(text, anchor), do: Checklist.section(text, anchor)

  defp missing(part),
    do:
      "Conductor could not give you #{name(part)} at this start. Read it at master of dendral/#{@guides_repo} " <>
        "before your first reply, and follow it in each reply."

  defp no_guide do
    [last | first] = @parts |> Enum.map(&name/1) |> Enum.reverse()

    "Conductor could not give you the guides at this start. Read #{first |> Enum.reverse() |> Enum.join(", ")} " <>
      "and #{last} at master of dendral/#{@guides_repo} before your first reply, and follow them in each reply." <>
      "\n\n" <> terms()
  end

  defp name({file, nil}), do: "`#{file}`"
  defp name({file, anchor}), do: "the section `##{anchor}` of `#{file}`"

  defp terms, do: Prompts.fill("guides/terms", file: @term_list)

  defp names(names), do: Enum.map_join(names, ", ", &("`" <> &1 <> "`"))
end

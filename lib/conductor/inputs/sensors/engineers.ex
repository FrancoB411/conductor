defmodule Conductor.Inputs.Sensors.Engineers do
  @moduledoc """
  Reads the state line of each running Engineer through the AI Session Adapter, and sends one `Engineers` Fact to the
  StateKeeper on each Poller pass (conductor#53). It changes nothing.

  A state line is `{"at":<Unix seconds>,"hook":<the hook name>,"input":<the hook input of Claude Code>}`. The Sensor checks each line where it
  enters: a line that it cannot read gives an Engineer with no hook, as a session with no line yet does, and the Sensor
  logs a warning for each such Engineer on each pass. From the input
  it keeps the hook name, what the Engineer said last (its last message at `Stop`, the message of a `Notification`,
  the question of an `AskUserQuestion` dialog) and the sender of a prompt: `tech-lead` for a prompt that holds
  `from=tech-lead`, `conductor` for one that holds `from=conductor` (the prompt files), and `owner` for any other. A
  `PostToolUse` line has no sender: `Conductor.Core.Stops` gives the end of an asking Stop to the Owner.

  It also asks whether the TechLead's session runs (conductor#291), and puts the answer in the Fact: `:running` or
  `:missing`. When `config :conductor, :tech_lead` is false (`TECH_LEAD=off`), it does not ask, and the Fact says nil,
  so Conductor starts no TechLead. While the TechLead's session runs, it reads the session's state line too, as it reads
  an Engineer's, and keeps the fingerprint of the to-do list that a prompt names (`Conductor.Core.ToDo.fingerprint_in/1`,
  conductor#275).
  """

  alias Conductor.Adapters.AISession, as: Adapter
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper

  require Logger

  @hooks ~w(UserPromptSubmit Stop Notification PreToolUse PostToolUse SessionEnd)

  @doc "Reads the state line of each running Engineer, and sends them to the StateKeeper as one `Engineers` Fact."
  @spec read_all() :: :ok
  def read_all do
    engineers =
      for {card, session, line} <- Adapter.engineers(), do: engineer(card, session, line)

    tech_lead = tech_lead()

    StateKeeper.update(%Engineers{
      engineers: engineers,
      tech_lead: tech_lead,
      tech_lead_line: tech_lead_line(tech_lead)
    })
  end

  defp tech_lead do
    cond do
      not Application.get_env(:conductor, :tech_lead, true) -> nil
      Adapter.tech_lead_running?() -> :running
      true -> :missing
    end
  end

  defp tech_lead_line(:running),
    do:
      struct!(
        Engineer,
        [card: "tech-lead", session: "tech-lead"] ++ fields(decode(Adapter.tech_lead_line()))
      )

  defp tech_lead_line(_tech_lead), do: nil

  defp engineer(card, session, line) do
    engineer = struct!(Engineer, [card: card, session: session] ++ fields(decode(line)))
    if engineer.hook == nil, do: log_no_line(session, line)
    engineer
  end

  # An Engineer with no line that the Sensor can read gives no Engineer Stop (conductor#53), so the Sensor says so on
  # each pass: the Owner sees the Engineers that Conductor cannot watch.
  defp log_no_line(session, nil),
    do:
      Logger.warning(
        "The Engineer #{session} has no state line: Conductor records no Engineer Stop for it"
      )

  defp log_no_line(session, _line),
    do:
      Logger.warning(
        "The Engineer #{session} has a state line that the Engineers Sensor cannot read: Conductor records no Engineer Stop for it"
      )

  defp decode(line) when is_binary(line) do
    case Jason.decode(line) do
      {:ok, decoded} -> decoded
      {:error, _reason} -> nil
    end
  end

  defp decode(nil), do: nil

  # The fields of a line that the Sensor can read; none for any other.
  defp fields(%{"at" => at, "input" => %{"hook_event_name" => hook} = input})
       when at in 0..253_402_300_799//1 and hook in @hooks,
       do: [
         hook: hook,
         at: DateTime.from_unix!(at),
         text: text(hook, input),
         from: from(hook, input),
         list: list(hook, input)
       ]

  defp fields(_unreadable), do: []

  defp text("Stop", input), do: string(input["last_assistant_message"])
  defp text("Notification", input), do: string(input["message"])

  defp text("PreToolUse", %{"tool_input" => %{"questions" => [%{"question" => question} | _more]}}),
       do: string(question)

  defp text(_hook, _input), do: nil

  defp from("UserPromptSubmit", %{"prompt" => prompt}) when is_binary(prompt) do
    cond do
      prompt =~ "from=tech-lead" -> "tech-lead"
      prompt =~ "from=conductor" -> "conductor"
      true -> "owner"
    end
  end

  # A prompt with no text comes from the Owner.
  defp from("UserPromptSubmit", _input), do: "owner"
  defp from(_hook, _input), do: nil

  defp list("UserPromptSubmit", %{"prompt" => prompt}), do: ToDo.fingerprint_in(prompt)
  defp list(_hook, _input), do: nil

  defp string(text) when is_binary(text), do: text
  defp string(_other), do: nil
end

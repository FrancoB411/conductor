defmodule Conductor.Core.Events.CheckRanAgain do
  @moduledoc """
  The Event the StateKeeper publishes after a `CardChanged` whose walk stops at a Check that the Owner or the TechLead
  asked to run again (conductor#204). `again` is the time of the newest request, in Unix seconds as text, or
  the digest of the changed Card text that asks for the code review (conductor#707). `commands`
  holds the fix that the CommandPicker picks from that `CardChanged`, with the time added to its fingerprint
  (`Conductor.Core.Fingerprinter.again/2`) and named in it (`:again`), with the name of the Check (`:check`,
  conductor#545). The name is context, not an input of the fix, so the fix key stays the same. The job queue keeps both
  in the fix job's args, so a restart rebuilds the request from there. When CI failed on two or more commits, the Fresh
  Start replaces the tell of red CI or of a stale Epic test, so it holds that Fresh Start (conductor#473). Each Command
  holds the Card text and the Epic of `CardChanged` (`CommandPicker.with_card_text/2`, conductor#526). The EventBus hands `commands` to ObanUniqueJob,
  which runs the fix once more.

  It is an Event of its own, not a field of `CardChanged`: Lean proves the laws of the CommandPicker on the exact
  shape of `CardChanged` (docs/decisions/0023-commandpicker-laws-with-lynx.md).
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Fingerprinter

  @type t :: %__MODULE__{card: String.t(), again: String.t(), commands: [CommandPicker.command()]}

  @enforce_keys [:card, :again, :commands]
  defstruct [:card, :again, :commands]

  @doc "The Event that follows `changed` when the walk names a request to run its stopping Check again; or none."
  @spec of([CardChanged.t()], map()) :: [t()]
  def of([%CardChanged{card: card, fix: fix} = changed], %{again: at} = walk) do
    commands =
      for %{fingerprint: fingerprint} = command <- fix_of(changed, fix),
          do:
            command
            |> Map.merge(%{fingerprint: Fingerprinter.again(fingerprint, at), again: at})
            |> named(walk)

    [%__MODULE__{card: card, again: at, commands: commands}]
  end

  def of(_changed, _walk), do: []

  # The command with the name of the Check that the walk stops at, which the request named.
  defp named(command, %{check: check}) when is_atom(check) and not is_nil(check),
    do: Map.put(command, :check, RunAgain.name(check))

  defp named(command, _walk), do: command

  # The fix that the CommandPicker picks from `changed`; when CI failed on two or more commits, the Fresh Start that
  # replaces the tell of red CI or of a stale Epic test (guides/architecture/card-lifecycle.md, "The Fresh Start").
  defp fix_of(changed, fix) do
    picked =
      CommandPicker.with_card_text(
        CommandPicker.pick(changed) ++ CommandPicker.update(changed),
        changed
      )

    case for(%{command: ^fix} = command <- picked, do: command) do
      [] when fix in [:tell_engineer, :notify_engineer] ->
        for %{command: :fresh_start} = command <- picked, do: command

      fixes ->
        fixes
    end
  end
end

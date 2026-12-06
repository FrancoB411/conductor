defmodule Conductor.Inputs.Sensors.EngineerFiles do
  @moduledoc """
  Reads what the tool policy needs to know of the files of a Card's Engineer (guides/architecture/tool-policy.md,
  section 1; conductor#126), for the API:

  - `file/2`: the file facts of one path that a tool call names: inside the Card's clone and ignored by git there,
    which the AI Session Adapter reads on the machine, and a locked file that the Card does not name;
  - `locked/1`: the locked files of the Card's repo that its Implementation Plan does not name
    (`Conductor.Core.Approval.unnamed_locked_files/2`), from the Card's last `Card` Fact.

  It reads and changes nothing else, and sends no Fact: the API judges one call with the answer.
  """

  alias Conductor.Adapters.AISession
  alias Conductor.Core.Approval
  alias Conductor.Runtime.StateKeeper

  @doc "The file facts of `path` for the Engineer of `card`: inside its clone, ignored by git, and a locked file."
  @spec file(String.t(), String.t()) :: %{
          inside: boolean(),
          ignored: boolean(),
          locked: boolean()
        }
  def file(card, path) do
    facts = AISession.file_facts(card, path)
    %{inside: facts.inside, ignored: facts.ignored, locked: facts.relative in locked(card)}
  end

  @doc "The locked files of the repo of `card` that its Implementation Plan does not name."
  @spec locked(String.t()) :: [String.t()]
  def locked(card), do: Approval.unnamed_locked_files(card, StateKeeper.card(card))
end

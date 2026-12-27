defmodule Conductor.Core.Stops.EngineerActs do
  @moduledoc """
  The Checks whose wait only the Card's Engineer ends (conductor#696, conductor#794). No Command of Conductor ends such
  a wait, so it is no error of Conductor.

  The functions are pure and small, so Lynx translates them with `Conductor.Core.Stops.Known`, which reads `act/2`.
  """

  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.NotDraft

  @doc """
  The act of the Engineer that alone ends a walk that stops at `check` with `result` (conductor#794): `:end_draft` for a
  draft pull request, `:remove_shortcut` for a shortcut tag that stays, or nil when another Actor ends the wait. While
  the Engineer works, the Card has no Stop, and with no Engineer the Card waits on Conductor, which starts one.
  """
  @spec act(module() | nil, :pass | :fail | :wait | nil) :: :end_draft | :remove_shortcut | nil
  def act(NotDraft, _result), do: :end_draft
  def act(NoShortcuts, :fail), do: :remove_shortcut
  def act(_check, _result), do: nil

  @doc """
  True when a walk that stops at `check` waits for the Engineer's answer to a Comment (`CommentAnswered`, conductor#696):
  the Engineer acts, so the Card has words and no Stop.
  """
  @spec comment?(module() | nil) :: boolean()
  def comment?(CommentAnswered), do: true
  def comment?(_check), do: false
end

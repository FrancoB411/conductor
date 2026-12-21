defmodule Conductor.Adapters.AISession.ClaudeCode.Config do
  @moduledoc """
  The config of the Claude Code Engineer (`config :conductor, Conductor.Adapters.AISession.ClaudeCode`): each key has a
  fixed default in config/config.exs, and `user_env` comes from config/runtime.exs.
  """

  @doc "The whole config."
  @spec all() :: keyword()
  def all, do: Application.get_env(:conductor, Conductor.Adapters.AISession.ClaudeCode, [])

  @doc """
  The program of the AI Coding Tool (conductor#622): the full path that AI_TOOL_PROGRAM gives, or `claude`, which PATH
  finds. The TechLead runs it, and each Engineer runs a copy of it.
  """
  @spec program() :: String.t()
  def program, do: Application.fetch_env!(:conductor, :ai_tool_program)

  @doc "The value of `key`."
  @spec setting(atom()) :: term()
  def setting(key), do: Keyword.fetch!(all(), key)
end

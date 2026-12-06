defmodule Conductor.Adapters.AISession.ClaudeCode.Config do
  @moduledoc """
  The config of the Claude Code Engineer (`config :conductor, Conductor.Adapters.AISession.ClaudeCode`): each key has a
  fixed default in config/config.exs, and `user_env` comes from config/runtime.exs.
  """

  @doc "The whole config."
  @spec all() :: keyword()
  def all, do: Application.get_env(:conductor, Conductor.Adapters.AISession.ClaudeCode, [])

  @doc "The value of `key`."
  @spec setting(atom()) :: term()
  def setting(key), do: Keyword.fetch!(all(), key)
end

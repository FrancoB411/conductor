defmodule Conductor.Adapters.GitHost do
  @moduledoc """
  Connects to the Git host (guides/architecture/modules.md, section 7). The GitHost Sensor and the Board Sensor read a
  Card through it, and the MergePullRequest Command merges through it.

  Each Git host is one module that implements this behaviour. The config names the one in use
  (`config :conductor, :git_host`); the tests name the in-memory test GitHost.
  """

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @typedoc "The pull request of a Card: its number, its newest commit, its CI result and whether it is merged."
  @type pull_request :: %{
          number: pos_integer(),
          head: String.t(),
          ci: String.t(),
          merged: boolean()
        }

  @doc ~s(The Board column of the Card, such as `"Draft"` or `"Build"`.)
  @callback column(card()) :: {:ok, String.t()}

  @doc "The open or merged pull request of the Card, or nil when it has none."
  @callback pull_request(card()) :: {:ok, pull_request() | nil}

  @doc "Merges the Card's pull request when its newest commit is still `head`."
  @callback merge(card(), head :: String.t()) :: :ok | {:error, term()}

  @doc "The Board column of the Card."
  @spec column(card()) :: {:ok, String.t()}
  def column(card), do: host().column(card)

  @doc "The pull request of the Card, or nil."
  @spec pull_request(card()) :: {:ok, pull_request() | nil}
  def pull_request(card), do: host().pull_request(card)

  @doc "Merges the Card's pull request at `head`."
  @spec merge(card(), String.t()) :: :ok | {:error, term()}
  def merge(card, head), do: host().merge(card, head)

  # shortcut: the test GitHost is the only Git host, the Gitea card adds the real one and names it in config
  defp host, do: Application.fetch_env!(:conductor, :git_host)
end

defmodule Conductor.Adapters.GitHost do
  @moduledoc """
  Connects to the Git host (guides/architecture/modules.md, section 7). The GitHost Sensor and the Board Sensor read a
  Card through it. The MergePullRequest Command merges, the StartEngineer Command adds the `Building` label, the
  MoveCard Command moves a Card and the ReportChange Command writes a comment through it. `add/2` adds one Card that
  is in no column to a column of the Board (conductor#77). Conductor never adds Cards to the Board on its own: only a
  Command that needs its own Card on the Board will add that one Card (conductor#49). No code calls it yet.

  Each Git host is one module that implements this behaviour. The config names the one in use
  (`config :conductor, :git_host`): `Conductor.Adapters.GitHost.Gitea` (`git_host/gitea.ex`), which reads and merges
  only the Cards of one Gitea project. The tests of card 4 name the in-memory test GitHost
  (`test/support/adapters/git_host/fake.ex`).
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

  @typedoc "The text of a Card (the body of its issue) and the names of its labels."
  @type card_text :: %{body: String.t(), labels: [String.t()], updated_at: String.t() | nil}

  @doc "The text and the label names of the Card, and the time of the newest edit of its issue."
  @callback card(card()) :: {:ok, card_text()} | {:error, term()}

  @doc "The paths of the files that the pull request numbered `number` of the Card's repo changes."
  @callback changed_files(card(), number :: pos_integer()) ::
              {:ok, [String.t()]} | {:error, term()}

  @doc "Writes a comment with the text `body` on the Card."
  @callback add_comment(card(), body :: String.t()) :: :ok | {:error, term()}

  @doc ~s(The Board column of the Card, such as `"Draft"` or `"Build"`.)
  @callback column(card()) :: {:ok, String.t()} | {:error, term()}

  @doc "The open or merged pull request of the Card, or nil when it has none."
  @callback pull_request(card()) :: {:ok, pull_request() | nil} | {:error, term()}

  @doc "Merges the Card's pull request when its newest commit is still `head`."
  @callback merge(card(), head :: String.t()) :: :ok | {:error, term()}

  @doc ~s(The Cards in one column of the Board, such as `"Build"`.)
  @callback cards_in(column :: String.t()) :: {:ok, [card()]} | {:error, term()}

  @doc "Adds the label named `label` to the Card."
  @callback add_label(card(), label :: String.t()) :: :ok | {:error, term()}

  @doc "Moves the Card into the Board column named `column`."
  @callback move(card(), column :: String.t()) :: :ok | {:error, term()}

  @doc "Adds the Card, which is in no column of the Board, to the Board column named `column`."
  @callback add(card(), column :: String.t()) :: :ok | {:error, term()}

  @doc "The text and the label names of the Card."
  @spec card(card()) :: {:ok, card_text()} | {:error, term()}
  def card(card), do: host().card(card)

  @doc "The paths of the files that pull request `number` of the Card's repo changes."
  @spec changed_files(card(), pos_integer()) :: {:ok, [String.t()]} | {:error, term()}
  def changed_files(card, number), do: host().changed_files(card, number)

  @doc "Writes the comment `body` on the Card."
  @spec add_comment(card(), String.t()) :: :ok | {:error, term()}
  def add_comment(card, body), do: host().add_comment(card, body)

  @doc "The pull request of the Card, or nil."
  @spec pull_request(card()) :: {:ok, pull_request() | nil} | {:error, term()}
  def pull_request(card), do: host().pull_request(card)

  @doc ~s(The Board column of the Card, such as `"Build"`: the Board Sensor reads one Card on a webhook, or a Card that left Build and Review.)
  @spec column(card()) :: {:ok, String.t()} | {:error, term()}
  def column(card), do: host().column(card)

  @doc "Merges the Card's pull request at `head`."
  @spec merge(card(), String.t()) :: :ok | {:error, term()}
  def merge(card, head), do: host().merge(card, head)

  @doc "The Cards in `column`."
  @spec cards_in(String.t()) :: {:ok, [card()]} | {:error, term()}
  def cards_in(column), do: host().cards_in(column)

  @doc "Adds `label` to the Card."
  @spec add_label(card(), String.t()) :: :ok | {:error, term()}
  def add_label(card, label), do: host().add_label(card, label)

  @doc "Moves the Card into `column`."
  @spec move(card(), String.t()) :: :ok | {:error, term()}
  def move(card, column), do: host().move(card, column)

  @doc "Adds the Card, which is in no column of the Board, to `column`."
  @spec add(card(), String.t()) :: :ok | {:error, term()}
  def add(card, column), do: host().add(card, column)

  defp host, do: Application.fetch_env!(:conductor, :git_host)
end

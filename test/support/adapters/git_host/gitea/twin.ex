defmodule Conductor.Adapters.GitHost.Gitea.Twin do
  @moduledoc """
  The Gitea twin: a stateful copy of the Gitea routes that the Gitea Adapter calls, for the tests (conductor#63,
  docs/decisions/0022-gitea-twin.md). `start/0` starts it once for the whole suite (test/test_helper.exs): Bandit serves
  `Conductor.Adapters.GitHost.Gitea.Twin.Router` on a free local port, and the app's config points the Gitea Adapter's `url` at it. So the
  real Gitea Adapter sends real HTTP, and every process (a test, the StateKeeper, a Command's job) reaches the twin with
  no setup.

  The twin holds one org (the Gitea Adapter's `org`) with one Board project (its `project`) and the four columns of the
  Board. Each test makes its own test repository with `new_repo/0`: its Cards, pull requests and CI results live under
  that repository only, so tests run at the same time and never share data. A test repository is test data in memory,
  not a code repository.

  The functions below are the Owner's and the Engineer's actions on Gitea, and the reads a test asserts on. The Gitea
  Adapter itself reaches the twin only over HTTP.
  """

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin.Answers

  @doc """
  Starts the twin for the suite and points the Gitea Adapter's `url` at it. The twin lives as long as the caller, the
  process of the test run.
  """
  @spec start() :: :ok
  def start do
    config = Application.get_env(:conductor, Gitea, [])

    children = [
      %{
        id: __MODULE__,
        start: {Agent, :start_link, [fn -> Answers.new(config) end, [name: __MODULE__]]}
      },
      Supervisor.child_spec(
        {Bandit,
         plug: Conductor.Adapters.GitHost.Gitea.Twin.Router,
         ip: :loopback,
         port: 0,
         startup_log: false},
        id: :http
      )
    ]

    {:ok, supervisor} = Supervisor.start_link(children, strategy: :one_for_one)
    [bandit] = for {:http, pid, _type, _modules} <- Supervisor.which_children(supervisor), do: pid
    {:ok, {_ip, port}} = ThousandIsland.listener_info(bandit)

    # The real Gitea's url stays for the contract tests, whose cassettes record and replay the real Gitea.
    Application.put_env(:conductor, __MODULE__, gitea_url: Keyword.fetch!(config, :url))
    Application.put_env(:conductor, Gitea, Keyword.put(config, :url, "http://127.0.0.1:#{port}"))
  end

  @doc "The base URL of the twin, the Gitea Adapter's `url`."
  @spec url() :: String.t()
  def url, do: :conductor |> Application.fetch_env!(Gitea) |> Keyword.fetch!(:url)

  @doc "Runs `fun` on the twin's state: `fun` gives `{reply, new_state}`. The Router answers each call with it."
  @spec update((map() -> {reply, map()})) :: reply when reply: term()
  def update(fun), do: Agent.get_and_update(__MODULE__, fun)

  @doc "Makes a new test repository, with its own Cards and pull requests, and gives its name."
  @spec new_repo() :: String.t()
  def new_repo do
    repo = "twin-#{System.unique_integer([:positive])}"
    update(&{repo, Answers.add_repo(&1, repo)})
  end

  @doc "The Owner files a Card in `repo` and the Board puts it in Draft. Gives the Card as `<repo>#<number>`."
  @spec add_card(String.t()) :: String.t()
  def add_card(repo), do: update(&Answers.add_card(&1, repo))

  @doc "The Owner drags the Card into the column titled `column`."
  @spec move(String.t(), String.t()) :: :ok
  def move(card, column), do: update(&{:ok, Answers.put_column(&1, card, column)})

  @doc "The Engineer opens a pull request whose body closes the Card, with `head` as its newest commit."
  @spec open_pull_request(String.t(), String.t()) :: :ok
  def open_pull_request(card, head), do: update(&{:ok, Answers.open_pull(&1, card, head)})

  @doc ~s(CI reports `state`, such as "success" or "failure", on the newest commit of the Card's pull request.)
  @spec ci(String.t(), String.t()) :: :ok
  def ci(card, state), do: update(&{:ok, Answers.put_ci(&1, card, state)})

  @doc "The Owner merges the Card's pull request."
  @spec owner_merges(String.t()) :: :ok
  def owner_merges(card), do: update(&{:ok, Answers.merge_newest(&1, card)})

  @doc """
  The next call of `route` about the Card fails, once: `500` or `404` answers that status, and `:timeout` answers
  only after the Gitea Adapter stopped waiting (`receive_timeout` in config/test.exs). `route` is one of the routes
  of one Card: `:labels`, `:move`, `:pulls`, `:status` or `:merge`.
  """
  @spec fail(String.t(), atom(), 500 | 404 | :timeout) :: :ok
  def fail(card, route, kind), do: update(&{:ok, Answers.put_fault(&1, card, route, kind)})

  @doc "The column title of the Card."
  @spec column(String.t()) :: String.t()
  def column(card), do: read(&Answers.issue(&1, card).column)

  @doc "The label names of the Card, oldest first."
  @spec labels(String.t()) :: [String.t()]
  def labels(card), do: read(&Answers.issue(&1, card).labels)

  @doc "The newest pull request of the Card: its number, head, state and whether it is merged."
  @spec pull_request(String.t()) :: map() | nil
  def pull_request(card), do: read(&Answers.newest_pull(&1, card))

  defp read(fun), do: Agent.get(__MODULE__, fun)
end

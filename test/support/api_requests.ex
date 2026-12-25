defmodule Conductor.Test.APIRequests do
  @moduledoc """
  The requests of the feature tests of the API (conductor#97, conductor#72): a caller of the API, as its Linux user and
  its token, and a Card whose column the StateKeeper holds, so an Engineer token of it holds.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Runtime,
      Conductor.Scope,
      Conductor.Test.LinuxUserHeader,
      Conductor.Test.TokenFiles,
      Conductor.Tokens,
      ConductorWeb
    ],
    exports: []

  import Plug.Conn, only: [put_req_header: 3]

  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens
  alias Phoenix.ConnTest

  @doc "The request `conn` of the caller with Linux user `user` and the bearer `token` (none for nil), to this machine's API."
  @spec as(Plug.Conn.t(), String.t(), String.t() | nil) :: Plug.Conn.t()
  def as(conn, user, token) do
    conn =
      %{conn | host: "localhost"}
      |> put_req_header("accept", "application/json")
      |> LinuxUserHeader.put(user)

    if token, do: put_req_header(conn, "authorization", "Bearer " <> token), else: conn
  end

  @doc """
  The items of `card` on the TechLead's to-do list, as the TechLead reads them through the to-do Query on `conn`
  (conductor#199, conductor#500).
  """
  @spec tech_lead_to_do(Plug.Conn.t(), String.t()) :: [map()]
  def tech_lead_to_do(conn, card) do
    %{"role" => "tech_lead", "items" => items} =
      conn
      |> as(LinuxUserHeader.conductor(), Tokens.tech_lead())
      |> ConnTest.dispatch(ConductorWeb.Endpoint, :get, "/api/queries/to_do", nil)
      |> ConnTest.json_response(200)

    for %{"card" => ^card} = item <- items, do: item
  end

  @doc """
  Sends a Clock Fact of the time now, as the Clock's first read does at a start (conductor#126): the API reads the
  time from the StateKeeper. The tests turn that first read off, so each test that reads the time sends its own, inside
  its sandbox. It waits for the writes of the Stops, so none runs after the sandbox ends.

  A test that passes its own times sends its first one here as `now` (conductor#351): a Stop that a Clock Fact of the
  real time opens would otherwise end at the test's earlier time, before it begins.
  """
  @spec clock_fact(DateTime.t()) :: :ok
  def clock_fact(now \\ DateTime.utc_now()) do
    :ok = StateKeeper.update_time(%Clock{now: DateTime.truncate(now, :second)})
    _state = :sys.get_state(StateKeeper)
    :ok
  end

  @doc """
  Starts a test of the TechLead's chat (conductor#325, conductor#447), after the sandbox of the database: a Clock Fact,
  as the API reads the time from the StateKeeper (conductor#126), and the request of the TechLead.
  """
  @spec tech_lead_chat() :: Plug.Conn.t()
  def tech_lead_chat do
    :ok = clock_fact()
    as(ConnTest.build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())
  end

  @doc """
  The live grants of the TechLead that move a Card into Build (conductor#325, conductor#447): the scenarios of a grant
  read them to see a grant start and end.
  """
  @spec move_grants() :: [map()]
  def move_grants do
    {live, _late} = StateKeeper.live_grants(Scope.tech_lead_account(), StateKeeper.now())
    Enum.filter(live, &(&1.rule == "move_into_build"))
  end

  @doc "A new Card whose Column Fact the StateKeeper holds: `column`."
  @spec card_in(String.t()) :: String.t()
  def card_in(column) do
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Column{card: card, column: column})
    card
  end

  @doc """
  Sends the line `line` of the TechLead's chat, as the TechLead's UserPromptSubmit hook does, through the real
  Endpoint: a line of the Owner may grant (guides/architecture/tool-policy.md, section 4).
  """
  @spec chat_line(Plug.Conn.t(), String.t()) :: Plug.Conn.t()
  def chat_line(conn, line),
    do:
      post_json(conn, "/api/hooks/user_prompt_submit", %{
        "hook_event_name" => "UserPromptSubmit",
        "prompt" => line
      })

  @doc """
  Ends a turn of the TechLead with the reply `reply`, as the TechLead's Stop hook does, through the real Endpoint: the
  EngineerState Sensor records it as the TechLead's session state, from which a "yes" reads the offer (conductor#461).
  """
  @spec tech_lead_reply(Plug.Conn.t(), String.t()) :: Plug.Conn.t()
  def tech_lead_reply(conn, reply),
    do:
      post_json(conn, "/api/hooks/stop", %{
        "hook_event_name" => "Stop",
        "last_assistant_message" => reply,
        "stop_hook_active" => false
      })

  @doc """
  Sends the answer to one question of the question tool, as the PostToolUse hook of a session does, through the real
  Endpoint (conductor#507): the question offers `options`, and `answer` is the label that the Owner clicked. The form
  is the output of `AskUserQuestion` of Claude Code 2.1.316: `questions` and `answers` (question text to answer), and
  `afkTimeoutMs` only when the dialog ended by itself. `output` adds to or replaces fields of that output, and `fields`
  adds fields of the hook input, such as `agent_id`.
  """
  @spec question_answer(Plug.Conn.t(), [String.t()], String.t(), map(), map()) :: Plug.Conn.t()
  def question_answer(conn, options, answer, output \\ %{}, fields \\ %{}) do
    question = %{
      "question" => "Which Card do I start?",
      "header" => "Next Card",
      "multiSelect" => false,
      "options" => for(label <- options, do: %{"label" => label, "description" => label})
    }

    answers = %{"Which Card do I start?" => answer}

    post_json(
      conn,
      "/api/hooks/post_tool_use",
      Map.merge(
        %{
          "hook_event_name" => "PostToolUse",
          "tool_name" => "AskUserQuestion",
          "tool_input" => %{"questions" => [question], "answers" => answers},
          "tool_response" =>
            Map.merge(%{"questions" => [question], "answers" => answers}, output),
          "tool_use_id" => "toolu_#{System.unique_integer([:positive])}"
        },
        fields
      )
    )
  end

  @doc """
  The answer to the hook `name` of a session with the input `params`, as the hook script sends it, through the real
  Endpoint (conductor#761).
  """
  @spec hook(Plug.Conn.t(), String.t(), map()) :: map()
  def hook(conn, name, params),
    do: conn |> post_json("/api/hooks/#{name}", params) |> ConnTest.json_response(200)

  @doc """
  The TechLead's session and the Engineer's session of a new Card in Build, as the requests of their hooks
  (conductor#761).
  """
  @spec sessions() :: %{tech_lead: Plug.Conn.t(), engineer: Plug.Conn.t()}
  def sessions do
    card = card_in("Build")
    conn = ConnTest.build_conn()

    %{
      tech_lead: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead()),
      engineer: as(conn, LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    }
  end

  @doc "The result of the MCP tool call `name` with `arguments`, through the real Endpoint's MCP route."
  @spec call_tool(Plug.Conn.t(), String.t(), map()) :: map()
  def call_tool(conn, name, arguments) do
    conn
    |> mcp("tools/call", %{name: name, arguments: arguments})
    |> ConnTest.json_response(200)
    |> Map.fetch!("result")
  end

  @doc """
  Saves `settings` with the Command `set_setting`, as the Owner with the Owner's proof, through the real Endpoint, as
  the Controls page tells the Owner to (conductor#203). Gives the saved Settings.
  """
  @spec save_settings(Plug.Conn.t(), map()) :: map()
  def save_settings(conn, settings) do
    conn
    |> as(LinuxUserHeader.owner(), nil)
    |> post_json("/api/commands/set_setting", %{settings: settings})
    |> ConnTest.json_response(200)
    |> Map.fetch!("saved")
  end

  @doc """
  The TechLead's request to run the Check named `check` of `card` again, through the real Endpoint (conductor#204):
  the reply.
  """
  @spec run_check_again(String.t(), String.t()) :: Plug.Conn.t()
  def run_check_again(card, check) do
    ConnTest.build_conn()
    |> as(LinuxUserHeader.conductor(), Tokens.tech_lead())
    |> post_json("/api/commands/run_check_again", %{card: card, check: check})
  end

  @doc "The MCP request `method` with `params`, through the real Endpoint's MCP route."
  @spec mcp(Plug.Conn.t(), String.t(), map()) :: Plug.Conn.t()
  def mcp(conn, method, params),
    do: post_json(conn, "/api/mcp", %{jsonrpc: "2.0", id: 1, method: method, params: params})

  defp post_json(conn, path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> ConnTest.dispatch(ConductorWeb.Endpoint, :post, path, Jason.encode!(body))
  end
end

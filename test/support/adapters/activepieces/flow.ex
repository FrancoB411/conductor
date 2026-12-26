defmodule Conductor.Adapters.Activepieces.Flow do
  @moduledoc """
  The alert flow of Activepieces as the tests see it (conductor#207): one recorded real answer of the alert flow,
  replayed with no network. The flow took the message and answered HTTP 200.

  The cassette `test/cassettes/activepieces_alert.json` holds the answer of the flow to a test message, recorded on
  Tue 2026-10-27: a POST of `subject` and `text`, the two fields that the flow reads. Its filter wrote the webhook as `url/0`, so the file names neither
  the host nor the flow id, and it holds no token: the webhook takes none.

  To record it again: delete the file, set `ACTIVEPIECES_ALERT_URL`, and run one `notify/1` of the Activepieces
  Adapter inside `ReqCassette.with_cassette/3` in `:record` mode with the filters of `with_flow/1`. The flow sends the
  Owner one email.
  """

  alias Conductor.Adapters.Activepieces

  @url "http://activepieces/api/v1/webhooks/flow"

  @doc "The webhook address that the recorded answer was saved under."
  @spec url() :: String.t()
  def url, do: @url

  @doc """
  Runs `fun` with the recorded flow as the webhook of the Activepieces Adapter, for a post from any process. The flow
  tells the test process each message that it gets, as `{:alert_flow_got, message}`. It changes the app's config, so
  only a test module with `async: false` calls it; it puts the old config back after.
  """
  @spec with_flow((-> result)) :: result when result: term()
  def with_flow(fun) do
    me = self()

    ReqCassette.with_cassette(
      "activepieces_alert",
      [
        cassette_dir: "test/cassettes",
        mode: :replay,
        # Each message differs from the recorded test message, so a post matches by its address alone.
        match_requests_on: [:method, :uri],
        filter_response_headers: ["set-cookie", "x-webhook-id"],
        filter_sensitive_data: [{~r{^https?://[^/]+/api/v1/webhooks/[^/?]+}, @url}]
      ],
      fn {module, opts} ->
        spy = fn conn ->
          {:ok, body, conn} = Plug.Conn.read_body(conn)
          send(me, {:alert_flow_got, Jason.decode!(body)})
          module.call(conn, module.init(opts))
        end

        with_config([url: @url, req_options: [plug: spy]], fun)
      end
    )
  end

  @doc """
  Runs `fun` with `config` as the config of the Activepieces Adapter. Only a test module with `async: false` calls it;
  it puts the old config back after.
  """
  @spec with_config(keyword(), (-> result)) :: result when result: term()
  def with_config(config, fun) do
    old = Application.get_env(:conductor, Activepieces, [])
    Application.put_env(:conductor, Activepieces, Keyword.merge(old, config))

    try do
      fun.()
    after
      Application.put_env(:conductor, Activepieces, old)
    end
  end

  @doc "The recorded request of the cassette: its JSON body as a map."
  @spec recorded_body() :: map()
  def recorded_body do
    %{"interactions" => [%{"request" => %{"body_json" => body}}]} =
      "test/cassettes/activepieces_alert.json" |> File.read!() |> Jason.decode!()

    body
  end

  @doc """
  The text of each message that the flow got in this test and that names `card`, the oldest first: the alerts of the Owner
  (conductor#207). Since conductor#182 a Delay writes no comment on the Card, so a test reads its alert here. It takes
  the messages of the flow from the mailbox of the test process, and keeps them for the next call.
  """
  @spec alerts(String.t()) :: [String.t()]
  def alerts(card) do
    got = Process.get(:alert_flow_got, []) ++ take_all()
    Process.put(:alert_flow_got, got)

    # `conductor#1` does not name `conductor#12`.
    names = Regex.compile!(Regex.escape(card) <> "(?!\\d)")
    for %{"text" => text} <- got, text =~ names, do: text
  end

  defp take_all do
    receive do
      {:alert_flow_got, message} -> [message | take_all()]
    after
      0 -> []
    end
  end
end

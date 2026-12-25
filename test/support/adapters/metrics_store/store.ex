defmodule Conductor.Adapters.MetricsStore.Store do
  @moduledoc """
  The store of the machine metrics, VictoriaMetrics 1.x, as the tests see it (conductor#669).

  - `with_recording/1` replays the recorded real answers of the store to one read of the Capacity Sensor, with no
    network. The cassette `test/cassettes/metrics_store_range.json` holds them, recorded on Fri 2026-12-25 from the
    store of the workstation. Its filter drops the random end of each container name, so the file names no deployment.
    To record it again, delete the file and run `test/conductor/inputs/sensors/capacity_test.exs` with
    `RECORD_CASSETTES=1` on the workstation: each request is a read.
  - `answer/1` answers each range query with the series that a test gives, in the form of the recorded answers.
  - `down/0` answers each query with HTTP 503.

  Each one changes the app's config, so only a test module with `async: false` calls it.
  """

  alias Conductor.Adapters.MetricsStore
  alias Plug.Conn
  alias Req.Test

  # The time of the newest sample of `answer/1`, on the store's grid of 5 minutes.
  @now 1_798_227_000
  @step 300
  @samples 288

  # The metric that only the query of each kind of signal names.
  @metrics %{
    memory: "node_memory_MemAvailable_bytes",
    swap: "node_memory_SwapFree_bytes",
    disk: "node_filesystem_avail_bytes",
    load: "node_load15",
    container: "container_memory_working_set_bytes"
  }

  @doc "The time of the newest sample of `line/2`, in Unix seconds."
  @spec now() :: integer()
  def now, do: @now

  @doc "The samples of 24 hours on a straight line from `from` to `to`, one each 5 minutes, as the store gives them."
  @spec line(number(), number()) :: [{integer(), float()}]
  def line(from, to) do
    for n <- 0..@samples,
        do: {@now - (@samples - n) * @step, from + (to - from) * n / @samples}
  end

  @doc "Runs `fun` with the recorded answers of the store."
  @spec with_recording((-> result)) :: result when result: term()
  def with_recording(fun) do
    ReqCassette.with_cassette(
      "metrics_store_range",
      [
        cassette_dir: "test/cassettes",
        mode: if(System.get_env("RECORD_CASSETTES") == "1", do: :record, else: :replay),
        match_requests_on: [:method, :uri, :query],
        filter_sensitive_data: [{~r/-[a-z0-9]{24}(?=")/, ""}]
      ],
      fn plug ->
        put_plug(plug)
        fun.()
      end
    )
  end

  @doc """
  Answers each range query from now on with `series`: a list of `{kind, labels, samples}`, such as
  `{:memory, %{"host" => "server"}, line(70, 70)}`.
  """
  @spec answer([{atom(), map(), [{integer(), number()}]}]) :: :ok
  def answer(series) do
    put_plug(fn conn ->
      query = Conn.fetch_query_params(conn).query_params["query"]

      result =
        for {kind, labels, samples} <- series,
            query =~ Map.fetch!(@metrics, kind),
            do: %{metric: labels, values: for({at, value} <- samples, do: [at, "#{value}"])}

      Test.json(conn, %{status: "success", data: %{resultType: "matrix", result: result}})
    end)
  end

  @doc "Answers each query from now on with HTTP 503."
  @spec down() :: :ok
  def down, do: put_plug(&Conn.send_resp(&1, 503, "down"))

  @doc "Sends each request of the Adapter to `plug` until the test ends."
  @spec put_plug(term()) :: :ok
  def put_plug(plug) do
    old = Application.fetch_env!(:conductor, MetricsStore)
    Application.put_env(:conductor, MetricsStore, Keyword.put(old, :req_options, plug: plug))
    ExUnit.Callbacks.on_exit(fn -> Application.put_env(:conductor, MetricsStore, old) end)
  end
end

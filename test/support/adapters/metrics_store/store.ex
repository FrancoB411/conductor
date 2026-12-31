defmodule Conductor.Adapters.MetricsStore.Store do
  @moduledoc """
  The store of the machine metrics, VictoriaMetrics 1.x, as the tests see it (conductor#669).

  - `with_recording/2` replays the recorded real answers of the store to one read of a Sensor, with no network. The
    cassette `test/cassettes/metrics_store_range.json` contains those of the Capacity Sensor, recorded on Wed
    2026-12-30, and `metrics_store_charts.json` those of the CapacityHours Sensor (conductor#732), recorded on Fri
    2026-12-25, both from the store of the workstation. The filter drops the random end of each container name, so no file names a deployment.
    To record one again, delete the file and run the test of its Sensor in `test/conductor/inputs/sensors/` with
    `RECORD_CASSETTES=1` on the workstation: each request is a read.
  - `answer/1` answers each range query with the series that a test gives, in the form of the recorded answers.
  - `down/0` answers each query with HTTP 503.
  - `silent/0` answers no query.

  Each one changes the app's config, so only a test module with `async: false` calls it.
  """

  alias Conductor.Adapters.MetricsStore
  alias Plug.Conn
  alias Req.Test

  # The address of the store on the workstation, which each recorded request names.
  @url "http://localhost:8428/api/v1"

  # The time of the newest sample of `answer/1`, on the store's grid of 5 minutes.
  @now 1_798_227_000
  @step 300
  @samples 288

  # The metric that only the query of each kind of signal names. No query names `container_working_set`, the memory of a
  # container with its file cache, or `load`, the load of Linux: a test gives one to show that Conductor does not
  # judge by it (conductor#772, conductor#801).
  @metrics %{
    memory: "node_memory_MemAvailable_bytes",
    swap: "node_memory_SwapFree_bytes",
    disk: "node_filesystem_avail_bytes",
    load: "node_load15",
    container: "container_memory_rss",
    container_working_set: "container_memory_working_set_bytes",
    cpu: "rate(node_cpu_seconds_total"
  }

  @doc "The time of the newest sample of `line/2`, in Unix seconds."
  @spec now() :: integer()
  def now, do: @now

  @doc """
  The samples of 24 hours up to `now` on a straight line from `from` to `to`, one each 5 minutes, as the store gives them.
  """
  @spec line(number(), number(), integer()) :: [{integer(), float()}]
  def line(from, to, now \\ @now) do
    for n <- 0..@samples,
        do: {now - (@samples - n) * @step, from + (to - from) * n / @samples}
  end

  @doc "Runs `fun` with the recorded answers of the store in the cassette `name`."
  @spec with_recording(String.t(), (-> result)) :: result when result: term()
  def with_recording(name, fun) do
    ReqCassette.with_cassette(
      name,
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
  `{:memory, %{"host" => "server"}, line(70, 70)}`. A sample of `:cpu` is the busy share of the 5 minutes up to it, and
  the answer averages the samples over the time that the query names, such as `[30m]`, as the store does.
  """
  @spec answer([{atom(), map(), [{integer(), number()}]}]) :: :ok
  def answer(series) do
    put_plug(fn conn ->
      query = Conn.fetch_query_params(conn).query_params["query"]

      result =
        for {kind, labels, samples} <- series,
            query =~ Map.fetch!(@metrics, kind),
            do: %{
              metric: labels,
              values: for({at, value} <- averaged(kind, samples, query), do: [at, "#{value}"])
            }

      Test.json(conn, %{status: "success", data: %{resultType: "matrix", result: result}})
    end)
  end

  defp averaged(:cpu, samples, query) do
    [_all, minutes] = Regex.run(~r/\[(\d+)m\]/, query)
    count = div(String.to_integer(minutes) * 60, @step)

    for {{at, _value}, n} <- Enum.with_index(samples, 1) do
      window = samples |> Enum.take(n) |> Enum.take(-count)
      {at, Enum.sum_by(window, &elem(&1, 1)) / length(window)}
    end
  end

  defp averaged(_kind, samples, _query), do: samples

  @doc "Answers each query from now on with HTTP 503."
  @spec down() :: :ok
  def down, do: put_plug(&Conn.send_resp(&1, 503, "down"))

  @doc "Answers no query from now on: each one waits until its reader gives up."
  @spec silent() :: :ok
  def silent, do: put_plug(fn _conn -> receive do: (:never -> :ok) end)

  @doc "Sends each request of the Adapter to `plug` until the test ends."
  @spec put_plug(term()) :: :ok
  def put_plug(plug) do
    old = Application.fetch_env!(:conductor, MetricsStore)
    Application.put_env(:conductor, MetricsStore, url: @url, req_options: [plug: plug])
    ExUnit.Callbacks.on_exit(fn -> Application.put_env(:conductor, MetricsStore, old) end)
  end
end

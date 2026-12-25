defmodule Conductor.Adapters.MetricsStore do
  @moduledoc """
  Reads the store of the machine metrics, VictoriaMetrics on this machine (conductor#668, conductor#669;
  guides/architecture/modules.md, section 7). The Capacity Sensor calls it once for each kind of signal.

  `last_day/1` sends one range query to the store's HTTP API: the last 24 hours, one sample each 5 minutes. It only
  reads. The store takes its own time as the end of the range, so no module of Conductor reads the clock for it. The
  store puts the samples on a fixed grid of 5 minutes, so two reads give the same time and value for the same sample.

  The config gives the address of the store's HTTP API (`config :conductor, Conductor.Adapters.MetricsStore, url: ...`), and
  `req_options` for the tests (`test/support/adapters/metrics_store/store.ex`).
  """

  @typedoc "One series of an answer: its labels, and its samples, each `{Unix seconds, value}`, the oldest first."
  @type series :: %{labels: %{String.t() => String.t()}, samples: [{integer(), float()}]}

  # A read of all the signals takes under 2 seconds, so a store that needs more for one query is down.
  @receive_timeout 5_000

  @doc """
  The series that `query`, a PromQL query, gives for the last 24 hours, each with at least one sample. An answer that
  is no HTTP 200 with a list of series, or no answer, gives `{:error, why}`.
  """
  @spec last_day(String.t()) :: {:ok, [series()]} | {:error, String.t()}
  def last_day(query) do
    config = Application.fetch_env!(:conductor, __MODULE__)

    [
      base_url: Keyword.fetch!(config, :url),
      url: "/query_range",
      params: [query: query, start: "-24h", step: "5m"],
      retry: false,
      receive_timeout: @receive_timeout
    ]
    |> Keyword.merge(Keyword.get(config, :req_options, []))
    |> Req.get()
    |> case do
      {:ok, %Req.Response{status: 200, body: %{"data" => %{"result" => result}}}}
      when is_list(result) ->
        {:ok, for(series <- result, %{samples: [_ | _]} = read <- [series(series)], do: read)}

      {:ok, %Req.Response{status: status}} ->
        {:error, "the metrics store answered HTTP #{status} with no list of series"}

      {:error, exception} ->
        {:error, "the metrics store did not answer: #{Exception.message(exception)}"}
    end
  end

  # The store writes each value as text. A value that is no number, such as "NaN" or "+Inf", is no sample.
  defp series(%{"metric" => labels, "values" => values}),
    do: %{
      labels: labels,
      samples:
        for([at, text] <- values, {value, ""} <- [Float.parse(text)], do: {trunc(at), value})
    }
end

defmodule Conductor.Adapters.Activepieces do
  @moduledoc """
  Sends one message to the Owner through an Activepieces flow (conductor#207; guides/architecture/modules.md,
  section 7). The ReportDelay Command calls it once for each Delay.

  `notify/1` posts the message as JSON, `subject` and `text`, to the webhook of the alert flow. The flow
  sends the Owner one email: the Owner names the address in the flow, not in Conductor. The config gives the
  webhook (`config :conductor, Conductor.Adapters.Activepieces, url: ...`, from `ACTIVEPIECES_ALERT_URL` in
  `config/runtime.exs`), and `req_options` for the tests (`test/support/adapters/activepieces/flow.ex`). The webhook
  takes no token, so its address is the secret: no answer and no log of this module names it.
  """

  @typedoc "One message to the Owner: the subject and the plain text of the email."
  @type message :: %{subject: String.t(), text: String.t()}

  # The flow answers at once and sends the email after, so a slow answer means that the flow is down.
  @receive_timeout 15_000

  @doc """
  Posts `message` to the flow once: `:ok` when the flow answers 2xx. `{:error, :no_url}` when the config names no
  webhook, and `{:error, why}` for any other answer, so the caller tries again later.
  """
  @spec notify(message()) :: :ok | {:error, :no_url | String.t()}
  def notify(%{subject: subject, text: text}) do
    case setting(:url) do
      url when url in [nil, ""] -> {:error, :no_url}
      url -> post(url, %{subject: subject, text: text})
    end
  end

  defp post(url, message) do
    [url: url, json: message, retry: false, receive_timeout: @receive_timeout]
    |> Keyword.merge(setting(:req_options) || [])
    |> Req.post()
    |> case do
      {:ok, %Req.Response{status: status}} when status in 200..299 ->
        :ok

      {:ok, %Req.Response{status: status}} ->
        {:error, "the Activepieces flow answered HTTP #{status}"}

      {:error, exception} ->
        {:error, "the Activepieces flow did not answer: #{Exception.message(exception)}"}
    end
  end

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.get(key)
end

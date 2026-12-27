defmodule Conductor.Inputs.Sensors.Measures.Written do
  @moduledoc """
  Reads what the Owner and the sessions wrote in a period, for the Measures Sensor (conductor#94, conductor#596). It
  gives the time of each line of the Owner in the TechLead chat. It also gives the time and the counts of each text of
  the TechLead and the Engineers, never the text. It is a module of its own because
  `Conductor.Inputs.Sensors.Measures` would else have more dependencies than Credo allows
  (guides/architecture/changing-code.md, "A Module With Too Many Jobs").
  """

  require Logger

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Measures
  alias Conductor.Core.ReplyScan

  @doc """
  The time of each prompt of the Owner in the TechLead chat log from `from` (included) to `to` (excluded). When
  this function cannot read the chat log, it logs one line and gives `:not_measured`.
  """
  @spec owner_messages(DateTime.t(), DateTime.t()) :: [DateTime.t()] | :not_measured
  def owner_messages(from, to) do
    case AISession.prompts(from, to) do
      {:ok, prompts} ->
        for prompt <- prompts, owner?(prompt.text), do: DateTime.from_unix!(prompt.at)

      {:error, reason} ->
        not_measured("chat log", reason)
    end
  end

  @doc """
  The time, the sentences and the rule breaks of each text that the TechLead or an Engineer wrote from `from` (included)
  to `to` (excluded): the texts of the Git host and the replies of the TechLead. When this function cannot read the Git
  host, it gives the error. When it cannot read the chat log, it cannot count the replies of the TechLead, so it logs
  one line and gives `:not_measured`.

  This function sorts the counts, the oldest first. So `Conductor.Core.Measures.changed/2` finds no change when the Git
  host gives the same texts in a new order.
  """
  @spec texts(DateTime.t(), DateTime.t()) ::
          {:ok, [Measures.text()] | :not_measured} | {:error, term()}
  def texts(from, to) do
    with {:ok, texts} <- GitHost.texts(from, to) do
      case AISession.replies(from, to) do
        {:ok, replies} -> {:ok, counts(texts ++ replies)}
        {:error, reason} -> {:ok, not_measured("replies", reason)}
      end
    end
  end

  defp counts(texts) do
    counts =
      for %{at: at, text: text} <- texts do
        %{sentences: sentences, breaks: breaks} = ReplyScan.legibility(text)
        {at, sentences, breaks}
      end

    for {at, sentences, breaks} <- Enum.sort(counts),
        do: {DateTime.from_unix!(at), sentences, breaks}
  end

  defp not_measured(what, reason) do
    Logger.error("The Measures Sensor could not read the TechLead #{what}: #{inspect(reason)}")
    :not_measured
  end

  defp owner?(text), do: EngineerState.from("UserPromptSubmit", %{"prompt" => text}) == "owner"
end

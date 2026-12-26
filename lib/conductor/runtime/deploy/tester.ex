defmodule Conductor.Runtime.Deploy.Tester do
  @moduledoc """
  The smoke test of a standby (guides/architecture/ui-and-operations.md, section 4). The standby runs it on itself
  before it may take the lock: it started (this code runs), its web page answers, and it reads the Board through the
  GitHost Adapter. It only reads, so it changes nothing.

  Each check is tried again on the shared wait (`Conductor.Runtime.Poller.wait_until/2`) until it passes or the time of
  the test ends: four fifths of `smoke_secs`, 4 of its 5 minutes, for all checks. The copy that runs the Deploy waits
  the full `smoke_secs` from the start of the standby. So the error of a test that failed reaches it in time, and it
  does not take the failure for a test that ran out of time (conductor#783). The test writes its result to the
  smoke file of the copy
  (`Copy.smoke_file/1`), where the copy that runs the Deploy reads it: the commit on the first line, then `ok` or
  `error: <why>`.

  **Bound:** one smoke file of two lines for each copy. `Conductor.Runtime.Deploy.Copy` states the bound of every
  Deploy file (guides/architecture/capacity.md).

  **Remover:** none needed: each smoke test writes the file of its copy again.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Poller

  # A column that every Board of Conductor has.
  @column "Build"

  @typedoc "The result of a smoke test."
  @type result :: :ok | {:error, String.t()}

  @doc "Runs the smoke test of `copy` at `commit`, and writes its result to the copy's smoke file."
  @spec run(Copy.t(), String.t()) :: result()
  def run(copy, commit) do
    deadline = System.monotonic_time(:millisecond) + Copy.config(:smoke_secs) * 800

    result =
      Enum.reduce_while(checks(copy), :ok, fn {name, check}, :ok ->
        left = deadline - System.monotonic_time(:millisecond)

        case Poller.wait_until(check, every: Copy.config(:wait_every), limit: left) do
          :ok -> {:cont, :ok}
          {:error, why} -> {:halt, {:error, "#{name}: #{why}"}}
        end
      end)

    write(copy, commit, result)
    result
  end

  defp checks(copy) do
    [
      {"its web page", fn -> page(Copy.port(copy)) end},
      {"the Board", &board/0}
    ]
  end

  defp page(port) do
    case Req.get("http://127.0.0.1:#{port}/", retry: false, receive_timeout: 30_000) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status}} -> {:error, "the page answered HTTP #{status}"}
      {:error, e} -> {:error, "the page did not answer: #{Exception.message(e)}"}
    end
  end

  defp board do
    case GitHost.cards_in(@column) do
      {:ok, _cards} -> :ok
      {:error, why} -> {:error, "the Board read failed: #{inspect(why)}"}
    end
  end

  # The path comes from the app's config, never from a Card or a user. A new file replaces the old one in one step,
  # so a reader never reads half of it.
  # sobelow_skip ["Traversal.FileModule"]
  defp write(copy, commit, result) do
    text =
      case result do
        :ok -> "#{commit}\nok\n"
        {:error, why} -> "#{commit}\nerror: #{why}\n"
      end

    path = Copy.smoke_file(copy)
    File.write!(path <> ".new", text)
    File.rename!(path <> ".new", path)
  end

  @doc "The result of the last smoke test of `copy`: `%{commit, result}`, or nil when it has none."
  @spec read(Copy.t()) :: %{commit: String.t(), result: result()} | nil
  # sobelow_skip ["Traversal.FileModule"]
  def read(copy) do
    with {:ok, text} <- File.read(Copy.smoke_file(copy)),
         [commit, outcome] <- String.split(text, "\n", parts: 2) do
      %{commit: commit, result: result(String.trim(outcome))}
    else
      _ -> nil
    end
  end

  defp result("ok"), do: :ok
  defp result("error: " <> why), do: {:error, why}
  defp result(text), do: {:error, "the smoke file holds no result: #{String.slice(text, 0, 200)}"}
end

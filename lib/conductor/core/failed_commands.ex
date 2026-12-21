defmodule Conductor.Core.FailedCommands do
  @moduledoc """
  The text of a Command that failed, for its `conductor-error` Stop (conductor#284), as a pure function: a Command that
  Oban runs again, or one that Oban stopped after its 3 tries (conductor#309). The text names the Command, its tries and the error of its last try, so the Delay comment and the to-do
  lists explain the Stop with no server log. `Conductor.Core.Helpers.Redact` removes each secret from the error before
  the error is cut. `StateKeeper.StopView` gives the text to `Conductor.Core.Stops` in the view of the Card.
  """

  alias Conductor.Core.Helpers.Redact

  @typedoc """
  A Command of a Card that failed: its name, the number of its tries, the error of its last try as Oban saved it (nil
  when Oban saved none), `stopped?`, true when Oban discarded its job and runs it no more, and the time of its last try
  (`at`, conductor#649).
  """
  @type t :: %{
          required(:command) => String.t(),
          required(:tries) => pos_integer(),
          required(:error) => String.t() | nil,
          required(:stopped?) => boolean(),
          optional(:at) => DateTime.t() | nil
        }

  # The most characters of the last error that the text keeps: the text then fits in the 4000 characters of a Stop's
  # text, with its code block closed.
  @error_length 3000

  # The first words of the error that Oban saves for a Command that gave `{:error, reason}`: the text says the rest.
  @oban_banner ~r/\A\*\* \(Oban\.PerformError\) \S+ failed with /

  @doc ~S'''
  The text of `failed`: the Command, its tries, whether Oban runs it again, and its last error in a code block, at most
  3000 characters of it, with no secret.

      iex> Conductor.Core.FailedCommands.text(%{command: "review_code", tries: 2, error: "** (Oban.PerformError) Conductor.Runtime.ObanUniqueJob failed with {:error, :timeout} TOKEN=abc", stopped?: false})
      "The Command `review_code` failed after 2 tries, and Oban runs it again. Its last error:\n\n```\n{:error, :timeout} TOKEN=[REDACTED]\n```"

      iex> Conductor.Core.FailedCommands.text(%{command: "merge_pull_request", tries: 3, error: "{:error, :timeout}", stopped?: true})
      "The Command `merge_pull_request` failed after 3 tries, and Oban runs it no more. Its last error:\n\n```\n{:error, :timeout}\n```"
  '''
  @spec text(t()) :: String.t()
  def text(%{command: command, tries: tries, error: error, stopped?: stopped?}) do
    tried = if tries == 1, do: "1 try", else: "#{tries} tries"
    next = if stopped?, do: "Oban runs it no more", else: "Oban runs it again"

    head = "The Command `#{command}` failed after #{tried}, and #{next}. Its last error:"

    # The cut comes after the redaction, so no cut leaves a part of a secret that the redaction cannot see.
    error =
      (error || "Oban saved no error.")
      |> String.replace(@oban_banner, "")
      |> String.trim()
      |> Redact.redact()
      |> String.slice(0, @error_length)

    head <> "\n\n```\n" <> error <> "\n```"
  end
end

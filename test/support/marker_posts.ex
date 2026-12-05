defmodule Conductor.MarkerPosts do
  @moduledoc """
  The marker posts check (guides/architecture/modules.md, sections 2 and 10; conductor#209): only a Command posts a
  comment on a Card, so each marker comment that the GitHost Sensor reads back comes from a Command that ObanUniqueJob
  ran. A Command is a module under `Conductor.Commands`. The check finds each call of the GitHost Adapter's
  `add_comment` in lib/, with its alias resolved, by the walk of the Credo checks (`Conductor.Check.Calls`, which
  test/test_helper.exs loads).

  `test/architecture/marker_posts_test.exs` runs it on this clone.
  """

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  # Each module outside the Commands that may post a comment, with its reason.
  @allowed %{
    "Mix.Tasks.Conductor.RepairLinks" =>
      "the one-time repair of conductor#160, an Owner tool outside the loop; its comments hold no marker"
  }

  @doc "The modules outside the Commands that may post a comment, each with its reason."
  def allowed, do: @allowed

  @doc """
  `:ok`, or `{:error, message}` when a module of `sources`, a list of `{path, text}`, posts a comment and is no
  Command and not allowed. The message names the file, the line and the module of each post.
  """
  @spec check([{Path.t(), String.t()}]) :: :ok | {:error, String.t()}
  def check(sources \\ lib_sources()) do
    breaks =
      for {path, text} <- sources,
          %{module: module, call: call, line: line} <- Calls.calls(Code.string_to_quoted!(text)),
          post?(call),
          not command?(module),
          not Map.has_key?(@allowed, module),
          do: "#{path}:#{line}: #{module || "a module"} calls #{call}"

    case breaks do
      [] ->
        :ok

      breaks ->
        {:error,
         "Only a Command posts a marker comment (guides/architecture/modules.md, section 2). Move each post into a " <>
           "Command of lib/conductor/commands/:\n" <> Enum.join(breaks, "\n")}
    end
  end

  @doc "Each source file of lib/, as `{path, text}`."
  def lib_sources,
    do: for(path <- Enum.sort(Path.wildcard("lib/**/*.ex")), do: {path, File.read!(path)})

  defp post?(call),
    do:
      String.starts_with?(call, "Conductor.Adapters.GitHost") and
        String.ends_with?(call, ".add_comment")

  defp command?(nil), do: false
  defp command?(module), do: String.starts_with?(module, "Conductor.Commands.")
end

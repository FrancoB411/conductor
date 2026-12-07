defmodule Conductor.Check.NoMessageToOtherProcess do
  @moduledoc """
  Fails the build at each message in `lib/` that a module sends straight to the process of another module
  (guides/architecture/boundary.md, rules 1, 5 and 6): `send/2`, `Process.send/3`, `Process.send_after`,
  `GenServer.call`, `GenServer.cast` and the `:gen_server` calls, when the target is not `self()`, `__MODULE__` or a
  named process on the `allowed` list of `.credo.exs`. A module reaches another module through that module's public
  function. The issue names the module, the call and its line.

  The `allowed` list holds the modules whose named process any module may message (conductor#124). A Card that needs
  one adds it in its own pull request, so the review sees it.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    param_defaults: [allowed: []],
    explanations: [
      check: """
      Send a message only to the module's own process (`self()` or `__MODULE__`). Reach another module through its
      public function (guides/architecture/boundary.md, rules 1, 5 and 6). A named process on the `allowed` list of
      `.credo.exs` also passes.
      """,
      params: [allowed: "The modules whose named process any module may send a message to."]
    ]

  alias Conductor.Check.Calls

  @calls ~w(send Kernel.send Process.send Process.send_after GenServer.call GenServer.cast :gen_server.call
            :gen_server.cast :gen_server.send_request :erlang.send :erlang.send_after)

  @impl true
  def run(%Credo.SourceFile{filename: "lib/" <> _} = source_file, params),
    do: Calls.issues(__MODULE__, source_file, params, &message(&1, allowed(params)))

  def run(_source_file, _params), do: []

  # The names of the modules on the `allowed` list, as `Calls` gives a target: "Conductor.Named".
  defp allowed(params), do: params |> Params.get(:allowed, __MODULE__) |> Enum.map(&inspect/1)

  defp message(%{module: module, call: call, args: args, target: target}, allowed) do
    if call in @calls and not own_process?(args) and target not in allowed,
      do: "#{module || "A module"} sends a message to another process with #{call}; call that module's function."
  end

  defp own_process?([{:self, _, []} | _]), do: true
  defp own_process?([{:__MODULE__, _, context} | _]) when is_atom(context), do: true
  defp own_process?(_args), do: false
end

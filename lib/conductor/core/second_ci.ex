defmodule Conductor.Core.SecondCI do
  @moduledoc """
  Decides whether a green branch that lacks a commit of master needs a second CI run before its merge (conductor#777;
  guides/architecture/card-lifecycle.md, "Which Card merges next"). The functions are pure.

  A branch needs none when master changed other files: no code file is both in the files that the branch changes and in
  the files that master gained since the branch last held it. The newest commit of master must also have a green or a
  running CI. In every other case the second CI run stays: a file that Conductor could not read, a red master, or a
  master with no CI result. No file is special: `mix.exs` or `config/` counts like any other code file.

  Text is no code file: Markdown, `guides/`, `docs/` and `LICENSE`, as the step "Code changed?" of
  `.gitea/workflows/pr-qa.yml` skips its checks for them.
  """

  @text ~r/(\.md\z|\Aguides\/|\Adocs\/|\ALICENSE\z)/

  @typedoc """
  What the GitHost read of a branch behind master: the files that the branch changes, the files that master gained since
  the branch last held it (`:unknown` when the GitHost could not tell), and the CI result of the newest commit of master
  (nil for none).
  """
  @type read :: %{
          required(:changed) => [String.t()] | :unknown,
          required(:gained) => [String.t()] | :unknown,
          required(:master_ci) => String.t() | nil,
          optional(atom()) => term()
        }

  @doc """
  True when a branch with the read `read` needs a second CI run before its merge.

      iex> read = %{changed: ["lib/a.ex"], gained: ["lib/b.ex"], master_ci: "success"}
      iex> Conductor.Core.SecondCI.needed?(read)
      false
      iex> Conductor.Core.SecondCI.needed?(%{read | gained: ["lib/b.ex", "lib/a.ex"]})
      true
      iex> Conductor.Core.SecondCI.needed?(%{read | gained: :unknown})
      true
      iex> Conductor.Core.SecondCI.needed?(%{read | master_ci: "failure"})
      true
      iex> Conductor.Core.SecondCI.needed?(%{changed: ["README.md"], gained: ["README.md"], master_ci: "pending"})
      false
  """
  @spec needed?(read()) :: boolean()
  def needed?(%{changed: changed, gained: gained, master_ci: ci})
      when is_list(changed) and is_list(gained) and ci in ["success", "pending"],
      do: Enum.any?(changed, &(&1 in gained and not text?(&1)))

  def needed?(_read), do: true

  defp text?(path), do: path =~ @text
end

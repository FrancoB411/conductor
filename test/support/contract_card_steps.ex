defmodule Conductor.ContractCardSteps do
  @moduledoc """
  The steps of the scenario "The shortcut is gone" of each Contract Card (guides/architecture/changing-code.md, "When
  Conductor Needs Two Cards"), for the feature tests of conductor#615 and conductor#546. The NoShortcuts Check reads
  the tags of the repo by `ShortcutTags.tags_in/1`, so the steps read them by the same function.
  """

  # Its own top-level boundary: only the feature tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [Conductor],
    exports: []

  import ExUnit.Assertions

  alias Conductor.ShortcutTags

  @doc "Each file that git tracks, as `{path, text}`: the input of `ShortcutTags.tags_in/1`."
  @spec files() :: [{String.t(), String.t()}]
  def files do
    {files, 0} = System.cmd("git", ["ls-files"])

    for path <- String.split(files, "\n", trim: true),
        File.regular?(path),
        do: {path, File.read!(path)}
  end

  @doc "Asserts that `tags` hold no tag `tag_id`, and that no tag of the repo names `card` as its upgrade Card."
  @spec assert_gone([map()], String.t(), String.t()) :: :ok
  def assert_gone(tags, tag_id, card) do
    assert tags != [], "the search reads the tags of the repo"
    assert for(%{id: ^tag_id} = tag <- tags, do: tag) == []
    assert {1, _no_tag} = ShortcutTags.card(File.cwd!(), card)
    :ok
  end
end

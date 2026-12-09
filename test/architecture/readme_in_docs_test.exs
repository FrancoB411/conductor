defmodule Conductor.Architecture.ReadmeInDocsTest do
  # guides/architecture/changing-code.md, "The App and Its Build": `mix docs` builds the README as a page of the Docs, and the Docs open on it
  # (conductor#389, conductor#372). The test reads the docs config of mix.exs, so a change that drops the README from
  # the Docs fails here.
  use ExUnit.Case, async: true

  test "mix docs builds the README, and the Docs open on it" do
    docs = Mix.Project.config()[:docs]
    assert "README.md" in docs[:extras]
    assert docs[:main] == "readme"
  end
end

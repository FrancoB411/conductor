defmodule Conductor.Runtime.Deploy.DocsTest do
  # dendral/conductor#363: the build of each Deploy serves the Docs of its own commit. The build runs in the copy at the
  # commit, so the Docs that `mix docs` writes there are the Docs of that commit. The test reads the build of
  # config/config.exs as production reads it, the deps of mix.exs and the endpoint.
  use ExUnit.Case, async: true

  alias Config.Reader
  alias Mix.Project

  test "the build of a Deploy writes the Docs of its commit where the release serves them" do
    build =
      Reader.read!("config/config.exs", env: :prod)[:conductor][Conductor.Runtime.Deploy][
        :build
      ]

    docs = Enum.find_index(build, &(&1 == ~w(mix docs)))
    assert docs, "the build of a Deploy runs no mix docs"
    assert docs > Enum.find_index(build, &(&1 == ~w(mix compile)))
    assert docs < Enum.find_index(build, &match?(["mix", "release" | _], &1))

    # mix deps.get --only prod, the first step of the build, gets ExDoc.
    {:ex_doc, _version, opts} = Enum.find(Project.config()[:deps], &(elem(&1, 0) == :ex_doc))
    assert :prod in opts[:only]

    # mix docs writes into the priv folder that the release holds, and the endpoint serves that folder at /docs.
    assert Project.config()[:docs][:output] == "priv/static/docs"

    assert File.read!("lib/conductor_web/endpoint.ex") =~
             ~s|Application.compile_env(:conductor, :docs_from, {:conductor, "priv/static/docs"})|
  end
end

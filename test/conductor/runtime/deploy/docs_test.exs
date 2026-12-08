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

  # conductor#372: ExDoc names the page of an extra by its :filename, or else by the base name of its file, and gives
  # `-1` and `-2` to two extras of one name. Then no page holds the name of `main`, and index.html leads to no page.
  test "each extra of the Docs has its own page name, and main names one of them" do
    docs = Project.config()[:docs]

    names =
      for extra <- docs[:extras] do
        case extra do
          {_path, opts} -> opts[:filename]
          path -> path |> Path.basename() |> Path.rootname() |> ExDoc.Utils.text_to_id()
        end
      end

    shared = names |> Enum.frequencies() |> Enum.filter(fn {_name, count} -> count > 1 end)
    assert shared == [], "these page names of the Docs belong to two extras: #{inspect(shared)}"
    assert docs[:main] in names, "main is #{docs[:main]}, which names no extra: #{inspect(names)}"
  end
end

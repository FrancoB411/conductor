defmodule Conductor.Architecture.NoDendralPlatformPathTest do
  @moduledoc """
  Fails when a file of `lib/`, `config/`, `priv/` or `guides/` names the scripts folder of a Dendral-Platform clone or
  Zellij (conductor#623, `Conductor.DendralPlatformPaths`). The failure names each file and line.
  """

  use ExUnit.Case, async: true

  alias Conductor.DendralPlatformPaths

  test "no file of Conductor names a path of Dendral-Platform" do
    assert DendralPlatformPaths.hits() == []
  end
end

defmodule Conductor.Runtime.Deploy.SettingsTest do
  # conductor#115: each copy reads ~/conductor/.env at its boot, as make start's bash reads it, in the forms of
  # .env.example. Not async: load/1 sets env vars of the OS process.
  use ExUnit.Case, async: false

  alias Conductor.Runtime.Deploy.Settings

  @moduletag :tmp_dir

  test "reads plain, quoted and exported values, and skips comments, other lines and empty values",
       %{tmp_dir: tmp} do
    text = """
    # A comment
    GITEA_URL=http://git.example:3000
    export GITEA_ORG=acme
    GITEA_PROJECT="My Board"
    CONDUCTOR_OWNER='ada'
    # GITEA_REVIEWER_TOKEN=
    GITEA_TOKEN=
    not a setting
    GITEA_ORG=acme-two
    """

    path = Path.join(tmp, ".env")
    File.write!(path, text)

    names = ~w(GITEA_URL GITEA_ORG GITEA_PROJECT CONDUCTOR_OWNER GITEA_TOKEN GITEA_REVIEWER_TOKEN)
    keep(names)
    Enum.each(names, &System.delete_env/1)

    assert Settings.load(Path.join(tmp, "none")) == :ok
    assert Enum.all?(names, &(System.get_env(&1) == nil))

    assert Settings.load(path) == :ok

    assert Map.new(names, &{&1, System.get_env(&1)}) == %{
             "GITEA_URL" => "http://git.example:3000",
             "GITEA_ORG" => "acme-two",
             "GITEA_PROJECT" => "My Board",
             "CONDUCTOR_OWNER" => "ada",
             "GITEA_TOKEN" => nil,
             "GITEA_REVIEWER_TOKEN" => nil
           }
  end

  test "load sets the file's names above the env, but never the names of the copy", %{
    tmp_dir: tmp
  } do
    names = ~w(PORT CONDUCTOR_COPY CONDUCTOR_STANDBY GITEA_ORG)
    keep(names)

    System.put_env(%{"PORT" => "4012", "CONDUCTOR_COPY" => "green", "GITEA_ORG" => "old"})
    System.delete_env("CONDUCTOR_STANDBY")
    path = Path.join(tmp, ".env")
    File.write!(path, "PORT=4999\nCONDUCTOR_COPY=blue\nCONDUCTOR_STANDBY=abc\nGITEA_ORG=acme\n")

    assert Settings.load(path) == :ok

    assert Map.new(names, &{&1, System.get_env(&1)}) ==
             %{
               "PORT" => "4012",
               "CONDUCTOR_COPY" => "green",
               "CONDUCTOR_STANDBY" => nil,
               "GITEA_ORG" => "acme"
             }
  end

  # Puts back the env vars `names` after the test.
  defp keep(names) do
    saved = Map.new(names, &{&1, System.get_env(&1)})

    on_exit(fn ->
      {unset, set} = Enum.split_with(saved, fn {_name, value} -> value == nil end)
      Enum.each(unset, fn {name, nil} -> System.delete_env(name) end)
      System.put_env(set)
    end)
  end
end

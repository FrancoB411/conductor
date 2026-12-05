defmodule Conductor.Runtime.Deploy.SettingsTest do
  # conductor#115: each Deploy reads ~/conductor/.env as make start's bash reads it, in the forms of .env.example.
  use ExUnit.Case, async: true

  alias Conductor.Runtime.Deploy.Settings

  @moduletag :tmp_dir

  test "reads plain, quoted and exported values, and skips comments, other lines and empty values",
       %{
         tmp_dir: tmp
       } do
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

    assert Map.new(Settings.with_file(path, [])) == %{
             "GITEA_URL" => "http://git.example:3000",
             "GITEA_ORG" => "acme-two",
             "GITEA_PROJECT" => "My Board",
             "CONDUCTOR_OWNER" => "ada"
           }
  end

  test "the names of the copy come on top of the file, and with no file they stand alone", %{
    tmp_dir: tmp
  } do
    path = Path.join(tmp, ".env")
    copy = [{"PORT", "4012"}, {"CONDUCTOR_COPY", "green"}]
    assert Settings.with_file(path, copy) == copy

    File.write!(path, "PORT=4999\nCONDUCTOR_COPY=blue\nGITEA_ORG=acme\n")

    assert Map.new(Settings.with_file(path, copy)) ==
             %{"PORT" => "4012", "CONDUCTOR_COPY" => "green", "GITEA_ORG" => "acme"}
  end
end

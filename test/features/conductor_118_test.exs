defmodule Conductor.Features.Conductor118Test do
  # dendral/conductor#118: a local `mix test` never writes into the real token folder, so the TechLead token of the
  # running Conductor holds. At each start, the app writes a TechLead token to the token folder of its config
  # (lib/conductor/application.ex). The When step loads the config of a test run, as `mix test` does, with the
  # ENGINEER_FOLDER of the shell, and the TechLead token goes to the token folder of that config.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the When step sets process-wide env vars and the token folder of the app's config.
  use Cabbage.Feature, async: false, file: "conductor-118.feature"

  alias Conductor.StartCommand
  alias Conductor.Tokens

  @moduletag :tmp_dir

  # Scenario: A local test run with ENGINEER_FOLDER set writes no real token

  defgiven ~r/^a shell that sets ENGINEER_FOLDER to a folder with a token folder in it\z/, _, %{
    tmp_dir: tmp
  } do
    real = Path.join(tmp, ".tokens")
    File.mkdir_p!(real)
    File.write!(Path.join(real, "tech-lead"), "the token of the running Conductor")
    File.write!(Path.join(real, "conductor-7"), "the token of an Engineer")
    {:ok, %{engineer_folder: tmp, real: real, before: snapshot(real)}}
  end

  defwhen ~r/^an Engineer runs mix test\z/, _, %{engineer_folder: engineer_folder} do
    folder = StartCommand.config(%{"ENGINEER_FOLDER" => engineer_folder}, :test)[Tokens][:folder]
    saved = Application.fetch_env!(:conductor, Tokens)

    try do
      Application.put_env(:conductor, Tokens, Keyword.put(saved, :folder, folder))
      :ok = Tokens.write_tech_lead()
    after
      Application.put_env(:conductor, Tokens, saved)
    end

    {:ok, %{folder: folder}}
  end

  defthen ~r/^no file of that token folder changes\z/, _, %{real: real, before: before} do
    assert snapshot(real) == before
    :ok
  end

  defthen ~r/^the tests write their tokens to the token folder of config\/test\.exs\z/, _, %{
    folder: folder
  } do
    assert folder == Path.expand("_build/test/.tokens")
    assert {:ok, _} = Tokens.verify(File.read!(Path.join(folder, "tech-lead")))
    :ok
  end

  # Each file of `folder`, with its text and its time of change.
  defp snapshot(folder) do
    for name <- File.ls!(folder), into: %{} do
      path = Path.join(folder, name)
      {name, {File.read!(path), File.stat!(path, time: :posix).mtime}}
    end
  end
end

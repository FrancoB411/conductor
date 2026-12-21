defmodule Conductor.Adapters.AISession.ClaudeCode.CardUserTest do
  @moduledoc """
  The Linux user of a Card and the writes into its home (lib/conductor/adapters/ai_session/claude_code/card_user.ex,
  card_files.ex and claude.ex; conductor#107). A test makes no Linux user: the stand-in sudo
  (test/fixtures/shell/sudo) records each call and runs it as the user of the test, and the root helper runs in its test
  mode. test/conductor/adapters/ai_session/claude_code/card_user_workstation_test.exs proves the kernel's refusal with two
  real users.
  """

  # Not async: the test changes the module's config, and puts the stand-in sudo first on the PATH of the whole VM.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Claude
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    homes = TestSetup.card_users(tmp)
    log = Path.join(tmp, "sudo.log")
    System.put_env("FAKE_SUDO_LOG", log)
    on_exit(fn -> System.delete_env("FAKE_SUDO_LOG") end)
    {:ok, %{homes: homes, home: Path.join(homes, "card-conductor-5"), log: log}}
  end

  test "the user runs each command through sudo -u, with its home and the PATH of Conductor after its own bin",
       %{
         home: home
       } do
    assert {:as, args, {:git, ["status"]}} = CardUser.command("conductor#5", {:git, ["status"]})
    [path] = for {"PATH", path} <- ClaudeCode.Config.setting(:user_env), do: path

    assert args == [
             "-n",
             "-u",
             "card-conductor-5",
             "--",
             "env",
             "HOME=" <> home,
             "PATH=" <> Path.join(home, ".local/bin") <> ":" <> path
           ]
  end

  test "the user gets the locale of Conductor after its PATH", %{home: home} do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    user_env = [{"LANG", "C.UTF-8"}, {"PATH", "/usr/bin"}, {"LC_ALL", "C.UTF-8"}]
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :user_env, user_env))

    assert {:as, args, {:git, ["status"]}} = CardUser.command("conductor#5", {:git, ["status"]})

    assert Enum.drop(args, 5) == [
             "HOME=" <> home,
             "PATH=" <> Path.join(home, ".local/bin") <> ":/usr/bin",
             "LANG=C.UTF-8",
             "LC_ALL=C.UTF-8"
           ]
  end

  test "the root helper makes the user once; a second create and a second delete change nothing",
       %{
         home: home,
         log: log
       } do
    assert CardUser.create("conductor#5") == :ok
    assert File.stat!(home).mode |> Bitwise.band(0o777) == 0o700
    assert CardUser.create("conductor#5") == :ok

    assert CardUser.delete("conductor#5") == :ok
    refute File.exists?(home)
    assert CardUser.delete("conductor#5") == :ok

    assert File.read!(log) =~ ~r/\A-n \S+session-user-root.sh create card-conductor-5\n/
  end

  test "the user writes a file of its home through a temporary file, with its mode; the bytes never go in an argument",
       %{home: home, log: log} do
    :ok = CardUser.create("conductor#5")
    file = Path.join(home, ".tokens/conductor-5")

    assert CardFiles.put("conductor#5", file, "the secret token", 0o600) == :ok

    assert File.read!(file) == "the secret token"
    assert File.stat!(file).mode |> Bitwise.band(0o777) == 0o600
    assert File.stat!(Path.dirname(file)).mode |> Bitwise.band(0o777) == 0o700
    refute File.exists?(file <> ".new")
    refute File.read!(log) =~ "the secret token"

    assert CardUser.read("conductor#5", file) == {:ok, "the secret token"}
    assert CardUser.read("conductor#5", file <> "-none") == {:error, :enoent}
  end

  test "a file of Conductor goes to the home whole, in chunks", %{home: home, tmp_dir: tmp} do
    :ok = CardUser.create("conductor#5")
    source = Path.join(tmp, "program")
    File.write!(source, :crypto.strong_rand_bytes(300_000))

    assert CardFiles.put(
             "conductor#5",
             Path.join(home, ".local/bin/claude"),
             {:file, source},
             0o755
           ) == :ok

    assert File.read!(Path.join(home, ".local/bin/claude")) == File.read!(source)
    assert File.stat!(Path.join(home, ".local/bin/claude")).mode |> Bitwise.band(0o777) == 0o755
  end

  test "a write that the user cannot make gives the error of its command", %{home: home} do
    :ok = CardUser.create("conductor#5")
    File.mkdir_p!(Path.join(home, "file.new"))

    assert {:error, {:sh, _code, _out}} =
             CardFiles.put("conductor#5", Path.join(home, "file"), "x", 0o600)
  end

  test "the files of Conductor's home go to the same paths of the Card's home, with their modes",
       %{
         home: home,
         tmp_dir: tmp
       } do
    :ok = CardUser.create("conductor#5")
    from = Path.join(tmp, "conductor-home")
    File.mkdir_p!(Path.join(from, ".ssh"))
    File.write!(Path.join(from, ".ssh/key"), "a key")
    File.chmod!(Path.join(from, ".ssh/key"), 0o600)
    File.mkdir_p!(Path.join(from, ".mix/archives"))
    File.write!(Path.join(from, ".mix/archives/hex"), "hex")
    File.write!(Path.join(from, "other"), "not copied")

    assert CardFiles.unpack("conductor#5", from, [".ssh/key", ".mix"]) == :ok

    assert File.read!(Path.join(home, ".ssh/key")) == "a key"
    assert File.stat!(Path.join(home, ".ssh/key")).mode |> Bitwise.band(0o777) == 0o600
    assert File.read!(Path.join(home, ".mix/archives/hex")) == "hex"
    refute File.exists?(Path.join(home, "other"))

    assert {:error, {:tar, _code, _why}} = CardFiles.unpack("conductor#5", from, ["none"])
  end

  test "the Claude login goes to the home without its refresh token; with no login, nothing goes",
       %{
         home: home,
         tmp_dir: tmp
       } do
    :ok = CardUser.create("conductor#5")
    login = Path.join(home, ".claude/.credentials.json")
    assert Claude.write_login("conductor#5") == :ok
    refute File.exists?(login)

    oauth = %{"accessToken" => "access", "refreshToken" => "refresh", "expiresAt" => 1}
    File.write!(Path.join(tmp, "credentials.json"), Jason.encode!(%{"claudeAiOauth" => oauth}))
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :claude_login, Path.join(tmp, "credentials.json"))
    )

    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

    assert Claude.write_login("conductor#5") == :ok

    assert Jason.decode!(File.read!(login)) == %{
             "claudeAiOauth" => %{"accessToken" => "access", "expiresAt" => 1}
           }

    assert File.stat!(login).mode |> Bitwise.band(0o777) == 0o600
  end

  test "a login file that is no login gives its path and why, and a login with no OAuth part goes as it is",
       %{
         home: home,
         tmp_dir: tmp
       } do
    :ok = CardUser.create("conductor#5")
    source = Path.join(tmp, "credentials.json")
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :claude_login, source))
    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

    File.write!(source, "[1, 2]")
    assert Claude.write_login("conductor#5") == {:error, {:claude_login, source, :not_a_login}}

    File.write!(source, "{oops")

    assert {:error, {:claude_login, ^source, %Jason.DecodeError{}}} =
             Claude.write_login("conductor#5")

    File.write!(source, ~s({"apiKey": "k"}))
    assert Claude.write_login("conductor#5") == :ok
    assert File.read!(Path.join(home, ".claude/.credentials.json")) == ~s({"apiKey":"k"})
  end

  test "with no claude on the PATH of Conductor, the user gets no program, and the error says why" do
    path = System.get_env("PATH")
    System.put_env("PATH", "/nonexistent")
    on_exit(fn -> System.put_env("PATH", path) end)

    assert {:error, reason} = Claude.program("conductor#5")
    assert reason =~ "no claude on the PATH of Conductor"
  end

  test "Conductor's own settings that are not an object give the user's file only the onboarding seen",
       %{
         home: home,
         tmp_dir: tmp
       } do
    :ok = CardUser.create("conductor#5")
    File.write!(Path.join(tmp, "own.json"), "[1]")
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :claude_settings, Path.join(tmp, "own.json"))
    )

    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

    assert Claude.settings("conductor#5", Path.join(home, "conductor-5")) == :ok
    settings = Jason.decode!(File.read!(Path.join(home, ".claude.json")))
    assert settings["hasCompletedOnboarding"] == true
    refute Map.has_key?(settings, "mcpServers")
  end

  # conductor#623: only the headersHelper of a gitea-mcp-headers.sh moves to the user's own copy.
  test "an MCP server with no Gitea header script keeps its values", %{home: home, tmp_dir: tmp} do
    :ok = CardUser.create("conductor#5")

    servers = %{
      "plain" => %{"type" => "http", "url" => "http://127.0.0.1:9/mcp"},
      "other" => %{
        "type" => "http",
        "url" => "http://127.0.0.1:8/mcp",
        "headersHelper" => "~/h.sh"
      }
    }

    File.write!(Path.join(tmp, "own.json"), Jason.encode!(%{"mcpServers" => servers}))
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :claude_settings, Path.join(tmp, "own.json"))
    )

    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

    assert Claude.settings("conductor#5", Path.join(home, "conductor-5")) == :ok
    assert Jason.decode!(File.read!(Path.join(home, ".claude.json")))["mcpServers"] == servers
  end

  test "a program that ends before it reads all its bytes gives its error", %{
    home: home,
    tmp_dir: tmp
  } do
    :ok = CardUser.create("conductor#5")
    # A file at the path of the folder stops the write at once, before the user reads the bytes.
    File.write!(Path.join(home, "folder"), "")
    source = Path.join(tmp, "big")
    File.write!(source, :binary.copy(<<0>>, 4_000_000))

    assert {:error, {:sh, _code, _out}} =
             CardFiles.put("conductor#5", Path.join(home, "folder/file"), {:file, source}, 0o600)
  end

  # The share of each Engineer's runtime (conductor#456): config/runtime.exs builds it into `user_env`.
  describe "the ERL_FLAGS of each Engineer, from config/runtime.exs" do
    setup do
      previous = System.get_env("CONDUCTOR_ENGINEER_SCHEDULERS")

      on_exit(fn ->
        if previous,
          do: System.put_env("CONDUCTOR_ENGINEER_SCHEDULERS", previous),
          else: System.delete_env("CONDUCTOR_ENGINEER_SCHEDULERS")
      end)
    end

    test "4 schedulers when no value is set, and the value of CONDUCTOR_ENGINEER_SCHEDULERS when it is set" do
      System.delete_env("CONDUCTOR_ENGINEER_SCHEDULERS")
      assert runtime() == {4, "+S 4:4 +SDcpu 4:4 +sbwt none +sbwtdcpu none +sbwtdio none"}
      System.put_env("CONDUCTOR_ENGINEER_SCHEDULERS", "")
      assert {4, _flags} = runtime()
      System.put_env("CONDUCTOR_ENGINEER_SCHEDULERS", "6")
      assert runtime() == {6, "+S 6:6 +SDcpu 6:6 +sbwt none +sbwtdcpu none +sbwtdio none"}
      System.put_env("CONDUCTOR_ENGINEER_SCHEDULERS", "64")
      assert {64, _flags} = runtime()
    end

    test "a value that is not a whole number from 1 to 64 gets a warning that names the variable, and 4" do
      for text <- ["0", "65", "four", "4.5", " 4"] do
        System.put_env("CONDUCTOR_ENGINEER_SCHEDULERS", text)

        assert ExUnit.CaptureIO.capture_io(:stderr, fn -> assert {4, _flags} = runtime() end) =~
                 "CONDUCTOR_ENGINEER_SCHEDULERS"
      end
    end
  end

  # The schedulers and the ERL_FLAGS of `user_env`, as a start of Conductor reads config/runtime.exs.
  defp runtime do
    config = Config.Reader.read!("config/runtime.exs", env: :test)[:conductor][ClaudeCode]
    [flags] = for {"ERL_FLAGS", flags} <- config[:user_env], do: flags
    {config[:schedulers_per_runtime], flags}
  end
end

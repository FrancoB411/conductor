defmodule Conductor.Features.Conductor273Test do
  # dendral/conductor#273: the ClaudeCode Adapter has one place for each Engineer, its Card's Linux user, and the
  # Linux user of Conductor sends only the TechLead token. The first scenario runs the real Claude Code Engineer with
  # its stand-ins (test/support/claude_code_test_setup.ex): the stand-in sudo records each call of a Card's user, and
  # the stand-in tmux records each call. The second sends each request through the real Endpoint, with the Linux user
  # of Conductor.Test.LinuxUserHeader.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-273.feature"

  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]
  import Phoenix.ConnTest

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    System.put_env("FAKE_TMUX_QUITS", "1")
    on_exit(fn -> System.delete_env("FAKE_TMUX_QUITS") end)
    {:ok, Map.put(TestSetup.setup(tmp), :conn, build_conn())}
  end

  # Scenario: No Engineer runs in the Engineer folder

  defgiven ~r/^no tmux session card-\* of the Linux user of Conductor\z/,
           _,
           %{card: card, folder: folder} do
    # The trace that a copy before conductor#107 left: a clone of the Card in the Engineer folder, and no home of the
    # Card's user. The Adapter took such a Card for one that runs as the Linux user of Conductor.
    old_clone = Path.join(folder, dash(card))
    File.mkdir_p!(Path.join(old_clone, ".git"))
    {:ok, %{old_clone: old_clone}}
  end

  defwhen ~r/^the Adapter lists, starts or stops an Engineer\z/, _, %{card: card} do
    # Before the start, the old code took the Card for one of the Engineer folder: it asked Conductor's own tmux server,
    # and wrote the settings into the old clone.
    listed_before = ClaudeCode.engineers()
    running_before? = ClaudeCode.running?(card)
    :ok = ClaudeCode.write_settings("card-" <> dash(card), [], [])
    :ok = ClaudeCode.start(card, "Build the Card")
    running? = ClaudeCode.running?(card)
    listed = ClaudeCode.engineers()
    :ok = ClaudeCode.write_settings("card-" <> dash(card), [], [])
    :ok = ClaudeCode.tell(card, "Go on.")
    :ok = ClaudeCode.stop(card)

    {:ok,
     %{
       listed_before: listed_before,
       running_before?: running_before?,
       running?: running?,
       listed: listed,
       after: ClaudeCode.engineers()
     }}
  end

  defthen ~r/^it acts only as the Card's Linux user\z/,
          _,
          %{card: card, old_clone: old_clone, home: home} = ctx do
    user = "card-" <> dash(card)
    assert ctx.listed_before == []
    refute ctx.running_before?
    assert ctx.running?
    assert ctx.listed == [{card, user}]
    assert ctx.after == []

    # Each tmux call ran through sudo as the Card's Linux user: none ran on the tmux server of Conductor's own user.
    # The list of the Engineers runs tmux in a shell of that user. The root helper makes and removes that same user.
    tmux_calls = lines(System.fetch_env!("FAKE_TMUX_LOG"))
    sudo_calls = lines(System.fetch_env!("FAKE_SUDO_LOG"))
    {as_user, by_root} = Enum.split_with(sudo_calls, &String.starts_with?(&1, "-n -u "))

    assert tmux_calls != []

    by_tmux =
      Enum.filter(as_user, &(&1 =~ ~r/tmux (new-session|has-session|send-keys|kill-session) /))

    assert length(by_tmux) == length(tmux_calls)
    for call <- as_user, do: assert(call =~ ~r/\A-n -u #{user} -- /)
    assert [create, delete] = by_root
    assert create =~ ~r/ create #{user}\z/
    assert delete =~ ~r/ delete #{user}\z/

    # The clone was in the Card's home, which the stop removed; the trace in the Engineer folder is not the Adapter's.
    refute File.exists?(home)
    assert File.dir?(Path.join(old_clone, ".git"))
    refute File.exists?(Path.join(old_clone, ".claude"))
  end

  # Scenario: The Linux user of Conductor sends no Engineer token

  defgiven ~r/^an Engineer token of a Card in Build\z/, _, _ctx do
    card = card_in("Build")
    {:ok, %{token_card: card, token: TokenFiles.engineer(card)}}
  end

  defwhen ~r/^a process of the Linux user of Conductor sends a Query with it\z/,
          _,
          %{conn: conn, token: token} do
    {:ok, %{reply: get(as(conn, LinuxUserHeader.conductor(), token), "/api/queries/who_am_i")}}
  end

  defthen ~r/^the API answers 401\z/, _, %{
    reply: reply,
    conn: conn,
    token: token,
    token_card: card
  } do
    assert %{"error" => "unauthenticated", "reason" => reason} = json_response(reply, 401)

    assert reason =~
             "the Linux user #{LinuxUserHeader.conductor()} runs Conductor and needs the TechLead token"

    # The same token holds for the Card's own Linux user.
    user = "card-" <> dash(card)
    own = get(as(conn, user, token), "/api/queries/who_am_i")
    assert %{"role" => "engineer", "card" => ^card} = json_response(own, 200)
  end

  defp lines(file), do: file |> File.read!() |> String.split("\n", trim: true)
  defp dash(card), do: String.replace(card, "#", "-")
end

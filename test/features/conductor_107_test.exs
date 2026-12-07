defmodule Conductor.Features.Conductor107Test do
  # dendral/conductor#107: each Card's Engineer runs as its own Linux user, `card-<repo>-<n>`, so no Engineer can read
  # or forge another Card's token. The steps run the real Claude Code Engineer with its stand-ins
  # (test/support/claude_code_test_setup.ex). The stand-in sudo (test/fixtures/shell/sudo) records each call and runs
  # it as the user of the test, and the root helper runs in its own test mode (SESSION_USER_TEST=1), so a test makes no
  # Linux user. The kernel's refusal itself needs two real users: test/conductor/adapters/ai_session/claude_code/
  # card_user_workstation_test.exs proves it on the workstation (`mix test --only card_users`).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-107.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    {:ok, Map.put(TestSetup.setup(tmp), :conn, build_conn())}
  end

  # Scenario: An Engineer cannot read another Card's token

  defgiven ~r/^the Engineers of Card A and Card B\z/, _, %{card: a} do
    {:ok, %{b: two_engineers(a)}}
  end

  defwhen ~r/^the Engineer of Card A reads the token file of Card B\z/, _, %{card: a, b: b} do
    File.write!(sudo_log(), "")
    token_b = token_file(b)
    {:ok, %{token_b: token_b, read: CardUser.run(a, {:cat, [token_b]})}}
  end

  defthen ~r/^the kernel refuses the read\z/, _, %{card: a, b: b, token_b: token_b} do
    # The read ran as the Linux user of Card A, as every command of its Engineer does.
    assert [read] = String.split(File.read!(sudo_log()), "\n", trim: true)
    assert read =~ ~r/\A-n -u card-#{dash(a)} -- env HOME=#{Regex.escape(CardUser.home(a))} /
    assert read =~ ~r{/cat #{Regex.escape(token_b)}\z}

    # The token of Card B is in the home of Card B's user only: the home is open to that user alone (0700) and the
    # file too (0600). So the kernel refuses each read of Card A's user.
    assert Path.dirname(Path.dirname(token_b)) == CardUser.home(b)
    assert mode(CardUser.home(b)) == 0o700
    assert mode(token_b) == 0o600
    refute CardUser.home(a) == CardUser.home(b)

    # The shared token folder of Conductor holds no Engineer token: only the TechLead's.
    tokens = Path.dirname(Tokens.tech_lead_file())
    for card <- [a, b], do: refute(File.exists?(Path.join(tokens, dash(card))))
  end

  # Scenario: The kernel proof names the Card

  defgiven ~r/^the Engineer of Card A sends a Query with the token of Card B\z/,
           _,
           %{card: a, conn: conn} do
    b = two_engineers(a)
    for card <- [a, b], do: :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    token_b = File.read!(token_file(b))
    {:ok, %{b: b, request: as(conn, "card-" <> dash(a), token_b)}}
  end

  defwhen ~r/^the Authenticator checks it\z/, _, %{request: request, b: b} do
    {:ok, %{reply: get(request, "/api/queries/card", %{"card" => b})}}
  end

  defthen ~r/^the API answers 401, because the Linux user names Card A\z/,
          _,
          %{reply: reply, card: a, b: b} do
    assert %{"error" => "unauthenticated", "reason" => reason} = json_response(reply, 401)

    assert reason ==
             "the token names #{b}, but the Linux user #{"card-" <> dash(a)} is of another Card"
  end

  # Scenario: No Engineer can sign a token

  defgiven ~r/^an Engineer\z/, _, %{card: card} do
    :ok = ClaudeCode.start(card, "Build the Card")
    :ok
  end

  defwhen ~r/^it looks for the secret that signs tokens\z/, _, %{card: card} do
    # Every file the Engineer's user can read in the test that the workstation has too: its home and the release of
    # Conductor. The repo's config/test.exs holds the key of the tests only.
    files =
      [CardUser.home(card), Application.app_dir(:conductor)]
      |> Enum.flat_map(&Path.wildcard(Path.join(&1, "**"), match_dot: true))
      |> Enum.filter(&File.regular?/1)

    {:ok, %{files: files}}
  end

  defthen ~r/^it finds none it can read\z/, _, %{files: files, card: card} do
    # The Endpoint's key signs each token (conductor#311). On the workstation it is in ~/conductor/secret-key-base, mode
    # 600, of Conductor's Linux user, which no Card's user can read.
    secret = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base]
    assert files != []

    for file <- files,
        do:
          refute(
            String.contains?(File.read!(file), secret),
            "#{file} holds the key that signs tokens"
          )

    # No committed config of the workstation holds a key: it comes from SECRET_KEY_BASE or the key file.
    for file <- ["config/prod.exs", "config/runtime.exs"],
        do: refute(File.read!(file) =~ ~r/secret_key_base: "/, "#{file} holds a key")

    # A key of the committed config of another environment signs no token that Conductor takes.
    for key <- committed_keys(), key != secret do
      forged = Phoenix.Token.sign(key, "conductor engineer token", card)
      assert Tokens.verify(forged) == {:error, :invalid}
    end
  end

  defp committed_keys do
    for file <- Path.wildcard("config/*.exs"),
        [_line, key] <- Regex.scan(~r/secret_key_base: "([^"]+)"/, File.read!(file)),
        do: key
  end

  # Starts the Engineer of `a` and of a new Card B, and gives Card B.
  defp two_engineers(a) do
    b = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(b)
    for card <- [a, b], do: :ok = ClaudeCode.start(card, "Build the Card")
    b
  end

  defp token_file(card), do: Path.join([CardUser.home(card), ".tokens", dash(card)])
  defp dash(card), do: String.replace(card, "#", "-")
  defp mode(path), do: Bitwise.band(File.stat!(path).mode, 0o777)
  defp sudo_log, do: System.fetch_env!("FAKE_SUDO_LOG")
end

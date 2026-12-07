defmodule Conductor.Adapters.AISession.ClaudeCode.CardUserWorkstationTest do
  @moduledoc """
  The three scenarios of conductor#107 on the real workstation: two real Card users, made by the installed root helper
  through its sudo rule, as the ClaudeCode Adapter makes them. CI has no root helper and no sudo rule, so the tests
  run only by hand: `mix test --only card_users`. Each test removes its users when it ends.
  """

  # Not async: the tests make and remove Linux users of the machine.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.CardFiles
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Inputs.API.Authenticator.Account
  alias Conductor.Inputs.API.Authenticator.ProcNet
  alias Conductor.Tokens

  @moduletag :card_users

  setup do
    # The config of a running Conductor: the real homes, the installed root helper and the PATH of this VM.
    config = Application.fetch_env!(:conductor, ClaudeCode)
    real = [homes: "/home", user_helper: "/opt/dendral-session-helper/session-user-root.sh"]
    Application.put_env(:conductor, ClaudeCode, Keyword.merge(config, real))
    number = 9_107_000 + rem(System.unique_integer([:positive]), 999)
    [a, b] = for n <- [number, number + 1], do: "conductortest##{n}"

    on_exit(fn ->
      for card <- [a, b], do: CardUser.delete(card)
      Application.put_env(:conductor, ClaudeCode, config)
    end)

    for card <- [a, b] do
      :ok = CardUser.create(card)
      :ok = CardFiles.put(card, token_file(card), Tokens.engineer(card), 0o600)
    end

    {:ok, %{a: a, b: b}}
  end

  test "An Engineer cannot read another Card's token: the kernel refuses the read", %{a: a, b: b} do
    assert {:ok, _token} = CardUser.run(b, {:cat, [token_file(b)]})
    assert {:error, {:cat, 1, out}} = CardUser.run(a, {:cat, [token_file(b)]})
    assert out =~ "Permission denied"
  end

  test "The kernel proof names the Card: a call of Card A's user with the token of Card B fails",
       %{a: a, b: b} do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
    {:ok, port} = :inet.port(listen)

    connect =
      Task.async(fn ->
        CardUser.run(a, {:bash, ["-c", "exec 3<>/dev/tcp/127.0.0.1/#{port}; sleep 2"]})
      end)

    {:ok, socket} = :gen_tcp.accept(listen, 5_000)
    {:ok, peer} = :inet.peername(socket)

    tables = Enum.map(["/proc/net/tcp", "/proc/net/tcp6"], &File.read/1)
    user = ProcNet.user_of(tables, File.read!("/etc/passwd"), peer)
    assert user == "card-" <> String.replace(a, "#", "-")

    {:ok, token_b} = CardUser.read(b, token_file(b))
    names = [owner: "nobody-owner", conductor: ProcNet.own_user()]

    assert Account.scope(user, token_b, names) ==
             {:error, "the token names #{b}, but the Linux user #{user} is of another Card"}

    Task.await(connect, 10_000)
  end

  test "No Engineer can sign a token: it can read no file and no memory of Conductor's user", %{
    a: a
  } do
    # The secret of the tokens lives in the memory of the BEAM of Conductor's user; the TechLead token and the cookie
    # key are files of that user's home.
    beam = System.pid()
    home = System.user_home!()
    files = [Path.join(home, "conductor/secret-key-base"), Tokens.file("tech-lead")]

    for path <- files ++ ["/proc/#{beam}/environ", "/proc/#{beam}/mem"] do
      assert {:error, {:head, _code, out}} = CardUser.run(a, {:head, ["-c", "1", path]})
      assert out =~ "Permission denied", path
    end

    assert {:error, {:ls, _code, out}} = CardUser.run(a, {:ls, [home]})
    assert out =~ "Permission denied"
  end

  defp token_file(card),
    do: Path.join([CardUser.home(card), ".tokens", String.replace(card, "#", "-")])
end

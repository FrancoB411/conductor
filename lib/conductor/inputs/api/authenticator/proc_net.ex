defmodule Conductor.Inputs.API.Authenticator.ProcNet do
  @moduledoc """
  Reads the Linux user of a local TCP connection from the kernel. A connection on the same machine has two sockets:
  the caller's, whose local address is the peer address that Conductor sees, and Conductor's own. Linux lists each
  socket with the uid of its owner in `/proc/net/tcp` and `/proc/net/tcp6`. `peer_user/1` finds the caller's socket
  there and names its uid from `/etc/passwd`. The harness reads the caller the same way
  (`Harness.Identifiers.Caller`).

  The word of a request never names its caller: the paths are the kernel's fixed tables.
  """

  # shortcut: [sc-d4b5b058] TCP and a /proc lookup, so any local process of a Linux user (a browser, a port forward,
  # socat) passes as that user; the upgrade path is a Unix socket with SO_PEERCRED, conductor#107

  @behaviour Conductor.Inputs.API.Authenticator.LinuxUser

  import Bitwise, only: [band: 2]

  @tables ["/proc/net/tcp", "/proc/net/tcp6"]
  @passwd "/etc/passwd"
  # The state of an open connection in /proc/net/tcp.
  @established "01"

  @impl true
  @doc "The Linux user of the caller's socket, or why it has none: a caller from another machine has no local socket."
  # The paths are the kernel's fixed tables, never a word of a request.
  # sobelow_skip ["Traversal.FileModule"]
  @spec peer_user(Plug.Conn.t()) :: {:ok, String.t()} | {:error, String.t()}
  def peer_user(conn) do
    %{address: ip, port: port} = Plug.Conn.get_peer_data(conn)

    case user_of(Enum.map(@tables, &File.read/1), passwd(), {v4(ip), port}) do
      nil ->
        {:error,
         "no local socket of #{:inet.ntoa(ip)}:#{port}: the caller is not on this machine"}

      user ->
        {:ok, user}
    end
  end

  @doc """
  The Linux user that owns the open socket whose local address is `peer`, or nil. `tables` holds the read of each
  socket table (`/proc/net/tcp`, `/proc/net/tcp6`), and `passwd` the text of `/etc/passwd`.
  """
  @spec user_of(
          [{:ok, String.t()} | {:error, term()}],
          String.t(),
          {:inet.ip_address(), integer()}
        ) ::
          String.t() | nil
  def user_of(tables, passwd, peer) do
    with uid when is_binary(uid) <- Enum.find_value(tables, &uid_of(&1, peer)),
         do: name(uid, passwd)
  end

  @impl true
  @doc "The Linux user that runs Conductor: the real uid of this process."
  @spec own_user() :: String.t()
  def own_user do
    [_uid, real | _rest] =
      "/proc/self/status"
      |> File.read!()
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "Uid:"))
      |> String.split()

    name(real, passwd())
  end

  # The uid of the open socket whose local address is `peer`, in one table; nil for a table Linux has not.
  defp uid_of({:error, _why}, _peer), do: nil

  defp uid_of({:ok, text}, peer) do
    text
    |> String.split("\n", trim: true)
    |> Enum.drop(1)
    |> Enum.find_value(&uid_if(String.split(&1), peer))
  end

  # The uid of one line of a table, when it is an open socket whose local address is `peer`.
  defp uid_if(
         [_sl, local, _remote, @established, _queues, _timer, _retransmits, uid | _rest],
         peer
       ),
       do: if(address(local) == peer, do: uid)

  defp uid_if(_fields, _peer), do: nil

  # "0100007F:1F90" is 127.0.0.1:8080: each 32-bit word of the address is in the machine's order (little-endian).
  defp address(hex) do
    [ip, port] = String.split(hex, ":")

    words =
      for <<word::little-32 <- Base.decode16!(ip, case: :mixed)>>,
        into: <<>>,
        do: <<word::big-32>>

    {v4(ip_tuple(words)), String.to_integer(port, 16)}
  end

  defp ip_tuple(<<a, b, c, d>>), do: {a, b, c, d}
  defp ip_tuple(<<_::binary-16>> = ip), do: List.to_tuple(for <<part::16 <- ip>>, do: part)

  # An IPv4 address that an IPv6 socket holds (::ffff:a.b.c.d) is the IPv4 address.
  defp v4({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: {div(high, 256), band(high, 255), div(low, 256), band(low, 255)}

  defp v4(ip), do: ip

  # The path is the fixed /etc/passwd of this module, never a word of a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp passwd, do: File.read!(@passwd)

  # The name of `uid` in the text of /etc/passwd.
  defp name(uid, passwd) do
    passwd
    |> String.split("\n", trim: true)
    |> Enum.find_value(fn line ->
      case String.split(line, ":") do
        [user, _password, ^uid | _rest] -> user
        _other -> nil
      end
    end)
  end
end

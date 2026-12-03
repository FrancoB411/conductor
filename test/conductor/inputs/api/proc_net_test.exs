defmodule Conductor.Inputs.API.Authenticator.ProcNetTest do
  @moduledoc """
  ProcNet reads the Linux user of a local TCP connection from the kernel's socket tables
  (lib/conductor/inputs/api/authenticator/proc_net.ex). The test opens a real local connection, so the kernel lists
  its socket; the Linux user who runs the tests owns it.
  """

  use ExUnit.Case, async: true

  alias Conductor.Inputs.API.Authenticator.ProcNet

  test "the Linux user of a local IPv4 connection is the user who opened it" do
    assert ProcNet.peer_user(conn_from(:inet, {127, 0, 0, 1})) == {:ok, ProcNet.own_user()}
  end

  test "an IPv4 address as an IPv6 socket holds it finds the same socket" do
    {client, {a, b, c, d}, port} = connect(:inet, {127, 0, 0, 1})
    mapped = {0, 0, 0, 0, 0, 0xFFFF, a * 256 + b, c * 256 + d}

    conn =
      Plug.Test.put_peer_data(Plug.Test.conn(:get, "/"), %{
        address: mapped,
        port: port,
        ssl_cert: nil
      })

    assert ProcNet.peer_user(conn) == {:ok, ProcNet.own_user()}
    :gen_tcp.close(client)
  end

  test "the user who runs Conductor is the user of this process" do
    assert ProcNet.own_user() == System.get_env("USER", ProcNet.own_user())
  end

  test "a caller from another machine has no local socket" do
    conn =
      Plug.Test.put_peer_data(Plug.Test.conn(:get, "/"), %{
        address: {192, 0, 2, 7},
        port: 40_000,
        ssl_cert: nil
      })

    assert {:error, reason} = ProcNet.peer_user(conn)
    assert reason =~ "192.0.2.7:40000" and reason =~ "not on this machine"
  end

  describe "user_of/3, on fixed text of the kernel's tables" do
    @header "  sl  local_address                         remote_address                        st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode"
    # ::1 port 8080 to ::1 port 50000, open (01), owned by uid 1000.
    @ipv6_line "   0: 00000000000000000000000001000000:1F90 00000000000000000000000001000000:C350 01 00000000:00000000 00:00000000 00000000  1000        0 12345 1 0000000000000000 20 4 0 10 -1"
    @passwd "root:x:0:0:root:/root:/bin/sh\nfranco:x:1000:1000::/home/franco:/bin/sh\n"

    test "an IPv6 socket names its user, when Linux has no IPv4 table" do
      tables = [{:error, :enoent}, {:ok, @header <> "\n" <> @ipv6_line}]
      assert ProcNet.user_of(tables, @passwd, {{0, 0, 0, 0, 0, 0, 0, 1}, 8080}) == "franco"
    end

    test "no open socket at the peer address names no user" do
      tables = [{:error, :enoent}, {:ok, @header <> "\n" <> @ipv6_line}]
      assert ProcNet.user_of(tables, @passwd, {{0, 0, 0, 0, 0, 0, 0, 1}, 9090}) == nil
    end
  end

  defp conn_from(family, ip) do
    {_client, ip, port} = connect(family, ip)
    Plug.Test.put_peer_data(Plug.Test.conn(:get, "/"), %{address: ip, port: port, ssl_cert: nil})
  end

  # A real local connection: the client's end, with its address and port as the server sees them.
  defp connect(family, ip) do
    {:ok, listen} = :gen_tcp.listen(0, [family, ip: ip, active: false])
    {:ok, port} = :inet.port(listen)
    {:ok, client} = :gen_tcp.connect(ip, port, [family, active: false])
    {:ok, _server} = :gen_tcp.accept(listen)
    {:ok, {client_ip, client_port}} = :inet.sockname(client)
    {client, client_ip, client_port}
  end
end

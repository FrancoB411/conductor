defmodule Conductor.Inputs.API.Authenticator.LinuxUser do
  @moduledoc """
  Reads the Linux user of a request from the kernel (guides/architecture/security-and-policy.md, section 2, item 2).
  The config names the module (`config :conductor, Conductor.Inputs.API.Authenticator, linux_user: ...`):
  `Conductor.Inputs.API.Authenticator.ProcNet` reads `/proc/net/tcp`; the tests name one that reads a test header.
  """

  @doc "The Linux user who owns the caller's end of the local connection, or why there is none."
  @callback peer_user(Plug.Conn.t()) :: {:ok, String.t()} | {:error, String.t()}

  @doc "The Linux user that runs Conductor."
  @callback own_user() :: String.t()
end

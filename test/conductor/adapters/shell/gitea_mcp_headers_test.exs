defmodule Conductor.Adapters.Shell.GiteaMcpHeadersTest do
  # conductor#623: the headersHelper of the Gitea MCP server, which Conductor copies into each Card user's home
  # (ClaudeCode.CardHome). It prints the header on stdout only for a token file that only its user can read.
  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  @script Path.expand("priv/adapters/shell/gitea-mcp-headers.sh")

  # A token of the Gitea form, made at each run, so the repo holds no value that looks like a secret.
  defp token, do: Base.encode16(:crypto.strong_rand_bytes(20), case: :lower)

  defp run(file) do
    System.cmd(@script, [], env: [{"GITEA_MCP_TOKEN_FILE", file}])
  end

  defp token_file(tmp, text, mode) do
    file = Path.join(tmp, "gitea-mcp.token")
    File.write!(file, text)
    File.chmod!(file, mode)
    file
  end

  test "a token file of mode 600 gives the Authorization header and exit 0", %{tmp_dir: tmp} do
    value = token()
    assert {out, 0} = run(token_file(tmp, value <> "\n", 0o600))
    assert Jason.decode!(out) == %{"Authorization" => "token " <> value}
  end

  test "a problem prints nothing on stdout and exits 1", %{tmp_dir: tmp} do
    assert {"", 1} = run(Path.join(tmp, "missing"))
    assert {"", 1} = run(token_file(tmp, token(), 0o644))
    assert {"", 1} = run(token_file(tmp, "not a token", 0o600))
  end

  test "a symbolic link to a token file is refused", %{tmp_dir: tmp} do
    file = token_file(tmp, token(), 0o600)
    link = Path.join(tmp, "link")
    File.ln_s!(file, link)
    assert {"", 1} = run(link)
  end
end

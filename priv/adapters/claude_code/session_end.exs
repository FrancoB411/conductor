# The report of the end of an Engineer session (conductor#117, guides/architecture/tool-policy.md, section 5). The
# session wrapper of the ClaudeCode Adapter runs it after `claude` ends, also after a crash, in the Engineer's tmux
# session (`Conductor.Adapters.AISession.ClaudeCode`). The Adapter copies it beside the token folder.
#
#   elixir --erl +Bi session_end.exs <card> <token file> <log file> <seconds per address> <API addresses> \
#     <started at> <exit code>
#
# <API addresses> holds each address of the API, in order, joined with commas. <started at> is the start of the
# session in Unix seconds, and <exit code> is the exit code of `claude`: 128 plus the number of the signal when a
# signal stopped it, as a shell gives it.
#
# It sends the Card, the exit code and the start to POST <address>/api/hooks/session_end with the session's token, and
# tries each address in turn until one takes it. The API counts the tokens from the transcripts. A report that no
# address took goes to the log file, one line each, with the reasons, so the Owner finds it. It reads the token at the
# end, as the Adapter writes a new token at each start of the Engineer. `+Bi` and the ignored signals keep the report
# alive when the terminal of the session closes or the Owner types Ctrl-C.
#
# Elixir, not shell (docs/decisions/20261205053910-shell-scripts-on-an-allowed-list.md). A BEAM start takes about half
# a second, and up to about 3 seconds on a busy machine. The report waits at most <seconds per address> for each
# address, 2 seconds in all with the default config, so the session ends in 10 seconds or less after `claude`.
#
# **Bound:** the log of each Card's session, `<folder>/<repo>-<n>.log`, gets one line of about 300 bytes for each
# session end that the API did not take: a few lines for each Card. After 1,000 Card runs, under 2 MB
# (guides/architecture/capacity.md).
#
# **Remover:** none yet, as for the state line of a Card: each log is a few KB.

[card, token_file, log, seconds, addresses, started_at, exit_code] = System.argv()

for signal <- [:sighup, :sigterm, :sigquit], do: :os.set_signal(signal, :ignore)

report =
  JSON.encode!(%{
    card: card,
    exit_code: String.to_integer(exit_code),
    started_at: String.to_integer(started_at)
  })

{seconds, _rest} = Float.parse(seconds)
wait = round(seconds * 1000)
{:ok, _apps} = Application.ensure_all_started(:inets)

# The answer of one address: :sent, or why it did not take the report.
send = fn address, token ->
  request =
    {~c"#{address}/api/hooks/session_end", [{~c"authorization", ~c"Bearer #{token}"}],
     ~c"application/json", report}

  case :httpc.request(:post, request, [timeout: wait, connect_timeout: wait], body_format: :binary) do
    {:ok, {{_version, status, _reason}, _headers, _body}} when status in 200..299 -> :sent
    {:ok, {{_version, status, _reason}, _headers, body}} -> "#{address} answered #{status}: #{body}"
    {:error, reason} -> "#{address} did not answer: #{inspect(reason)}"
  end
end

reasons =
  case File.read(token_file) do
    {:ok, token} ->
      addresses
      |> String.split(",", trim: true)
      |> Enum.reduce_while([], fn address, reasons ->
        case send.(address, String.trim(token)) do
          :sent -> {:halt, :sent}
          reason -> {:cont, [reason | reasons]}
        end
      end)

    {:error, reason} ->
      ["no token in #{token_file}: #{:file.format_error(reason)}"]
  end

if reasons != :sent do
  line = "#{started_at} not sent: #{report}; #{reasons |> Enum.reverse() |> Enum.join("; ")}\n"
  File.write(log, line, [:append])
end

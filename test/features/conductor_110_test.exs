defmodule Conductor.Features.Conductor110Test do
  # dendral/conductor#110: the server log of a copy rotates at a fixed size. conductor#215 moved the log from a shell
  # script to OTP's file handler, logger_std_h: config/runtime.exs gives each copy's Logger the file
  # ~/conductor/server-<copy>.log, with max_no_bytes and max_no_files. The scenario reads that config as a release of
  # the copy Green reads it, in a home in a temporary folder, and runs a handler of the same config with a size of
  # 1,000 bytes, so the test writes 1 KB and not 10 MB.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the step sets and restores process-wide env vars (Conductor.StartCommand.all_config/2).
  use Cabbage.Feature, async: false, file: "conductor-110.feature"

  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.StartCommand

  @size 1_000
  @handler :conductor_110
  # A line of 99 characters and its newline: 10 lines fill the log to its size.
  @line String.duplicate("x", 99)

  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-110-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(tmp, "conductor"))

    on_exit(fn ->
      _ = :logger.remove_handler(@handler)
      File.rm_rf!(tmp)
    end)

    {:ok, %{tmp: tmp}}
  end

  defgiven ~r/^a copy whose server log reaches the size limit\z/, _, %{tmp: tmp} do
    config = server_log_config(tmp, "green")
    log = Path.join(tmp, "conductor/server-green.log")

    # The release of a copy logs to its file in the Conductor home, at the size of the Deploy config, with one old log.
    assert config[:file] == String.to_charlist(log)
    assert config[:max_no_bytes] == Copy.config(:log_bytes)
    assert config[:max_no_files] == 1
    assert config[:compress_on_rotate] == true

    :ok =
      :logger.add_handler(@handler, :logger_std_h, %{
        config: config |> Map.new() |> Map.put(:max_no_bytes, @size),
        formatter: {:logger_formatter, %{template: [:msg, "\n"], single_line: true}},
        filter_default: :stop,
        filters: [only_110: {&:logger_filters.domain/2, {:log, :sub, [@handler]}}]
      })

    # 10 lines: the log reaches its size, and has not rotated.
    write(10)
    assert File.stat!(log).size == @size
    refute File.exists?(log <> ".0.gz")
    {:ok, %{log: log}}
  end

  defwhen ~r/^the copy writes one more line\z/, _, _ctx do
    write(1)
    :ok
  end

  defthen ~r/^the log rotates, and the total log size stays under the bound in capacity\.md\z/,
          _,
          %{log: log} do
    old = log <> ".0.gz"
    assert File.exists?(old)

    # logger_std_h moves the log after the write that passes its size: the old log holds that line too, and the new
    # log starts empty. So each log holds at most its size and one line.
    assert File.read!(log) == ""
    assert :zlib.gunzip(File.read!(old)) == String.duplicate(@line <> "\n", 11)
    assert File.stat!(log).size + File.stat!(old).size <= 2 * @size

    # capacity.md states the bound of the prod size: two logs of each copy, for two copies.
    capacity = File.read!("guides/architecture/capacity.md")
    assert capacity =~ "#{div(4 * Copy.config(:log_bytes), 1_000_000)} MB"
  end

  defp write(lines) do
    for _ <- 1..lines, do: :logger.error(@line, %{domain: [@handler]})
    :ok = :logger_std_h.filesync(@handler)
  end

  # The config of Logger's default handler that config/runtime.exs gives a release of the copy `copy`, with each
  # setting a copy needs and HOME in `home`.
  defp server_log_config(home, copy) do
    %{
      "HOME" => home,
      "CONDUCTOR_COPY" => copy,
      "PORT" => "4012",
      "DATABASE_PATH" => Path.join(home, "conductor/conductor.db"),
      "SECRET_KEY_BASE" => String.duplicate("x", 64),
      "CONDUCTOR_OWNER" => "the-owner",
      "GITEA_URL" => "http://git.test:3000",
      "GITEA_ORG" => "acme",
      "GITEA_PROJECT" => "Board",
      "GITEA_TOKEN" => "read-110",
      "ENGINEER_REPO_BASE" => "ssh://git@git.test/acme",
      "ENGINEER_FOLDER" => Path.join(home, "engineers")
    }
    |> StartCommand.all_config(:prod)
    |> get_in([:logger, :default_handler, :config])
  end
end

defmodule Conductor.Features.Conductor124Test do
  # dendral/conductor#124: the Secret Scan checks the gitleaks download against its pinned checksum, Credo checks alias
  # use, and the migrate check reads an ENTRYPOINT script. The steps run the real scripts of CI with System.cmd, and
  # Credo with the settings of .credo.exs (Conductor.CodeSimple).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-124.feature"

  alias Conductor.CodeSimple
  alias Credo.Check.Design.AliasUsage

  @moduletag :tmp_dir

  @secret_scan ".gitea/workflows/secret-scan.yml"
  @install ~r/run: (scripts\/install-gitleaks\.sh) (\S+) ([0-9a-f]{64})\s/
  @migrate_check Path.expand("scripts/check-migrate-on-start.sh")

  # Scenario: A changed gitleaks download fails the Secret Scan

  defgiven ~r/^a gitleaks download whose checksum is not the published one\z/, _, %{tmp_dir: tmp} do
    # A stand-in gitleaks that leaves a mark when it runs, packed as the release packs it.
    File.mkdir_p!(Path.join(tmp, "release"))
    stand_in = Path.join(tmp, "release/gitleaks")
    File.write!(stand_in, "#!/bin/sh\ntouch \"#{tmp}/gitleaks-ran\"\n")
    File.chmod!(stand_in, 0o755)
    tarball = Path.join(tmp, "gitleaks.tar.gz")
    {_, 0} = System.cmd("tar", ["-czf", tarball, "-C", Path.join(tmp, "release"), "gitleaks"])
    {:ok, %{dir: tmp, url: "file://" <> tarball}}
  end

  # The install step of the Secret Scan, with the version and the pinned sum of the workflow, and the stand-in download.
  defwhen ~r/^CI runs the Secret Scan\z/, _, %{dir: dir, url: url} do
    workflow = File.read!(@secret_scan)
    [_, script, version, sum] = Regex.run(@install, workflow)
    bin = Path.join(dir, "bin")
    File.mkdir_p!(bin)

    result =
      System.cmd(Path.expand(script), [version, sum, bin],
        env: [{"GITLEAKS_URL", url}],
        stderr_to_stdout: true
      )

    {:ok, %{workflow: workflow, bin: bin, result: result}}
  end

  defthen ~r/^the Secret Scan fails before it runs gitleaks\z/, _, %{
    workflow: workflow,
    bin: bin,
    dir: dir,
    result: {out, code}
  } do
    assert code == 1
    assert out =~ "checksum"
    refute File.exists?(Path.join(bin, "gitleaks"))
    refute File.exists?(Path.join(dir, "gitleaks-ran"))
    # A failed step stops the job, so the scan step after it never runs.
    {install, _} = :binary.match(workflow, "scripts/install-gitleaks.sh")
    {scan, _} = :binary.match(workflow, "run: gitleaks git")
    assert install < scan
  end

  # Scenario: Credo names a nested module called in full

  defgiven ~r/^code that calls a nested module in full many times\z/, _, _ do
    source = """
    defmodule Conductor.Commands.Notify do
      def a, do: Conductor.Runtime.Keeper.get()
      def b, do: Conductor.Runtime.Keeper.put(:x)
    end
    """

    {:ok, %{sources: [{source, "lib/conductor/commands/notify.ex"}]}}
  end

  defwhen ~r/^CI runs Credo\z/, _, %{sources: sources} do
    {:ok, %{issues: CodeSimple.check_issues(AliasUsage, sources)}}
  end

  defthen ~r/^Credo names the call\z/, _, %{issues: issues} do
    assert [issue | _] = issues
    assert {issue.filename, issue.line_no} == {"lib/conductor/commands/notify.ex", 2}
    assert issue.trigger == "Conductor.Runtime.Keeper"
    assert issue.message =~ "Nested modules could be aliased"
  end

  # Scenario: The migrate check reads an ENTRYPOINT script

  defgiven ~r/^an app with migrations whose Dockerfile ENTRYPOINT script runs bin\/migrate and then the server\z/,
           _,
           %{tmp_dir: tmp} do
    File.mkdir_p!(Path.join(tmp, "priv/repo/migrations"))
    File.mkdir_p!(Path.join(tmp, "rel"))
    File.touch!(Path.join(tmp, "priv/repo/migrations/20261028000000_create_report_clicks.exs"))

    File.write!(
      Path.join(tmp, "rel/entrypoint.sh"),
      "#!/bin/sh\nset -e\n/app/bin/migrate\nexec /app/bin/server\n"
    )

    File.write!(Path.join(tmp, "Dockerfile"), """
    FROM x
    COPY rel/entrypoint.sh /app/entrypoint.sh
    ENTRYPOINT ["/app/entrypoint.sh"]
    """)

    {:ok, %{dir: tmp}}
  end

  defwhen ~r/^CI runs the migrate check\z/, _, %{dir: dir} do
    {:ok, %{result: System.cmd(@migrate_check, [dir], stderr_to_stdout: true)}}
  end

  defthen ~r/^the check passes\z/, _, %{result: {out, code}} do
    assert {code, out =~ "ok:"} == {0, true}, out
  end
end

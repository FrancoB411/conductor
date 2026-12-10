defmodule Conductor.Features.Conductor437Test do
  # dendral/conductor#437: Conductor runs Phoenix 1.8.18, which fixes CVE-2026-121807 (EEF-CVE-2026-121807), so
  # mix hex.audit in the job code-scan finds no advisory. The test reads mix.lock and the job's workflow, and needs no
  # network: the job Code Scan / code-scan on the pull request runs the live audit.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-437.feature"

  @workflow ".gitea/workflows/code-scan.yml"

  # The first version of the 1.8 line with the fix, by https://osv.dev/vulnerability/EEF-CVE-2026-121807.
  @fixed "1.8.18"

  # Scenario: Code Scan passes

  defgiven ~r/^mix.lock pins phoenix 1.8.18\z/, _, _state do
    {:ok, %{phoenix: locked_version(:phoenix)}}
  end

  defwhen ~r/^CI runs the job code-scan on the pull request\z/, _, _state do
    {:ok, %{scan: File.read!(@workflow)}}
  end

  defthen ~r/^mix hex.audit finds no package with a security advisory\z/, _, %{
    phoenix: phoenix,
    scan: scan
  } do
    assert scan =~ "run: mix hex.audit",
           "#{@workflow}: the job code-scan does not run mix hex.audit"

    assert Version.match?(phoenix, ">= #{@fixed} and < 1.9.0"),
           "mix.lock pins phoenix #{phoenix}, which EEF-CVE-2026-121807 affects; run mix deps.update phoenix"
  end

  defthen ~r/^the job passes\z/, _, %{phoenix: phoenix} do
    # The app runs the version that mix.lock pins, so the suite tests the fixed Phoenix.
    assert to_string(Application.spec(:phoenix, :vsn)) == phoenix
  end

  defp locked_version(package) do
    {lock, _} = Code.eval_file("mix.lock")
    {:hex, ^package, version, _, _, _, _, _} = Map.fetch!(lock, package)
    version
  end
end

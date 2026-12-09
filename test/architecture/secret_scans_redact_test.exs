defmodule Conductor.Architecture.SecretScansRedactTest do
  @moduledoc """
  Never print a secret (conductor#376): each gitleaks scan that CI or a script runs passes `--redact`. A scan without it
  prints the value of each finding in the log of CI, and each reader of the repo can read that log. A scan is a line
  that runs `gitleaks` with a scan command: `git`, `dir`, `detect`, `protect` or `stdin`.
  """
  use ExUnit.Case, async: true

  @files [".gitea/workflows/*.{yml,yaml}", "scripts/**/*", "Makefile"]

  test "each gitleaks scan of CI and of the scripts passes --redact" do
    files = @files |> Enum.flat_map(&Path.wildcard/1) |> Enum.filter(&File.regular?/1)
    scans = for path <- files, scan <- scans(File.read!(path)), do: {path, scan}

    # CI runs two scans: the Secret Scan scans the commits of the pull request, Publish to GitHub the whole history.
    assert length(Enum.filter(scans, fn {path, _} -> path =~ "secret-scan.yml" end)) == 1
    assert length(Enum.filter(scans, fn {path, _} -> path =~ "publish-github.yml" end)) == 1

    for {path, {line, text}} <- scans do
      assert text =~ ~r/(^|\s)--redact(\s|=|\z)/,
             "#{path}:#{line} runs gitleaks without --redact, so its log prints each secret it finds: #{text}"
    end
  end

  test "the check finds a scan without --redact" do
    workflow = """
    steps:
      - run: scripts/install-gitleaks.sh 8.30.1 abc
      - run: gitleaks git --redact --log-opts="--all" .
      - run: gitleaks git --no-banner --log-opts="--all" .
    """

    assert [{3, _}, {4, bare}] = scans(workflow)
    refute bare =~ "--redact"
  end

  # Each line that runs a gitleaks scan, as {line number, text}.
  defp scans(text) do
    for {line, n} <- text |> String.split("\n") |> Enum.with_index(1),
        line =~ ~r/(^|[\s:;&|(])gitleaks\s+(git|dir|detect|protect|stdin)\b/,
        do: {n, String.trim(line)}
  end
end

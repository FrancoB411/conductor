defmodule Conductor.ReleaseVersion do
  @moduledoc """
  Compares the version of Conductor with the release tags of a clone (conductor#729). A release tag is `v` and a
  version, such as `v0.2.0`. The version is right when it is newer than the newest release tag, or when its own tag is
  on the commit of the clone: that commit is the release.
  """

  alias Conductor.TestGit

  @doc """
  `:ok`, `{:error, why}` that names both versions, or `{:skip, why}` for the clone `dir` with no release tag. A git that
  fails raises, so a missing repo never passes.
  """
  @spec check(String.t(), Path.t()) :: :ok | {:skip, String.t()} | {:error, String.t()}
  def check(version, dir) do
    case releases(dir, []) do
      [] ->
        {:skip, "this clone has no release tag, so nothing tells the newest release"}

      releases ->
        newest = Enum.max(releases, Version)

        if Version.compare(version, newest) == :gt or
             Version.parse!(version) in releases(dir, ["--points-at", "HEAD"]),
           do: :ok,
           else:
             {:error,
              "mix.exs says version #{version}, and the newest release tag is v#{newest}. " <>
                "Set the version in mix.exs to the next release."}
    end
  end

  defp releases(dir, args) do
    for "v" <> version <- dir |> TestGit.git!(["tag", "--list" | args]) |> String.split("\n"),
        {:ok, release} <- [Version.parse(version)],
        do: release
  end
end

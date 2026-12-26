defmodule Conductor.BrowserAssets do
  @moduledoc """
  The built stylesheets and scripts that the browser tests load, each built once in a test run
  (`Conductor.OncePerRun`, conductor#774). A test that changes a style, or that checks the build itself, builds its own
  into a folder of its own, as `mix site.build` does.
  """

  alias Conductor.OncePerRun

  @doc "The app's stylesheet, in `priv/static`: `mix tailwind conductor`."
  @spec stylesheet() :: :ok
  def stylesheet, do: once("tailwind", "conductor")

  @doc "The app's scripts, in `priv/static`: `mix esbuild conductor`."
  @spec scripts() :: :ok
  def scripts, do: once("esbuild", "conductor")

  @doc "The stylesheet of the approved designs, in `test/visual/designs/out`: `mix tailwind designs`."
  @spec designs() :: :ok
  def designs, do: once("tailwind", "designs")

  defp once(task, profile) do
    OncePerRun.get({task, profile}, fn ->
      Mix.Task.rerun(task, [profile])
      :ok
    end)
  end
end

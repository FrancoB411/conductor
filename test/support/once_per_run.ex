defmodule Conductor.OncePerRun do
  @moduledoc """
  Makes a thing once in a test run, for each test file that needs it (conductor#774). One `mix test` is one BEAM, and
  each browser job of CI runs one `mix test`, so a job makes each shared thing once.

  Who shares what: the Storybook pictures (`Conductor.StoryPictures`), the stylesheets and the scripts
  (`Conductor.BrowserAssets`) and the built site (`Conductor.BuiltSite`). The scenarios of one test file share its
  Playwright run (`Conductor.MenuBrowser`, `Conductor.LandingBrowser`, conductor#771).
  """

  @doc """
  The result of `make` for `key`. The first call of the run calls `make`. Each later call gets the same result, and a
  call at the same time waits for it. When `make` raises, nothing is kept, so the next call makes it again.
  """
  @spec get(term(), (-> result)) :: result when result: term()
  def get(key, make) do
    key = {__MODULE__, key}

    :global.trans({key, self()}, fn ->
      with :none <- :persistent_term.get(key, :none) do
        result = make.()
        :persistent_term.put(key, {:made, result})
        {:made, result}
      end
    end)
    |> elem(1)
  end
end

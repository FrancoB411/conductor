defmodule Conductor.Factory do
  @moduledoc """
  Builds the app's test data (dendral/guides `testing.md`, "The Data States"): `build(:thing)`, `build_list(3, :thing)`.

  Add one `<thing>_factory/0` per schema, from the extremes of real production data. `insert/1` writes through the
  app's Repo.
  """
  use ExMachina.Ecto, repo: Conductor.Runtime.Storage.Repo
end

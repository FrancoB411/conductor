defmodule Conductor.Runtime.Storage.Repo do
  @moduledoc """
  The Ecto repository of Conductor's SQLite database.

  The Runtime boundary exports no `Repo`: only the StateKeeper, which a later Card builds inside Runtime, and Oban
  for its own jobs table call it (guides/architecture/boundary.md, rule 11).
  """

  use Ecto.Repo,
    otp_app: :conductor,
    adapter: Ecto.Adapters.SQLite3
end

defmodule Conductor.Commands.Proof do
  @moduledoc "Proof only: a Command calls Repo (rule 11)."
  def run, do: Conductor.Runtime.Storage.Repo.all(Oban.Job)
end

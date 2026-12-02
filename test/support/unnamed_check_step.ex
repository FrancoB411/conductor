defmodule Conductor.UnnamedCheckStep do
  @moduledoc """
  A CheckStep of the tests that does not name the Facts it reads: it has no `facts/0` (conductor#71). The scenario of
  the fingerprint lists check gives it to the check, which must fail and name it. It declares no behaviour, so the
  compiler does not stop it first.
  """

  @doc "Passes when the Card's pull request is merged."
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(_facts), do: :fail

  @doc "No Command fixes it."
  def fix, do: nil
end

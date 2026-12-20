defmodule Conductor.Test.ApprovalComments do
  @moduledoc """
  Conductor writes one approval comment on each Card that the Owner moves into Build (conductor#543). A test of another
  Card that counts the comments or the Commands of a Card leaves that comment out with these functions.
  """

  # Its own top-level boundary: the tests call it.
  use Conductor.Boundaries.Declare, top_level?: true, deps: [{Conductor, :compile}], exports: []

  @approval "<!-- approved-input-changed input=approved "

  @doc "`comments`, the texts of the comments on a Card, but the approval comments."
  @spec others([String.t()]) :: [String.t()]
  def others(comments), do: Enum.reject(comments, &String.contains?(&1, @approval))

  @doc "The same `{:ok, comments}` of a test GitHost, but the approval comments."
  @spec others_ok({:ok, [String.t()]}) :: {:ok, [String.t()]}
  def others_ok({:ok, comments}), do: {:ok, others(comments)}

  @doc "True for the args of the job that writes an approval comment."
  @spec approval_job?(map()) :: boolean()
  def approval_job?(args),
    do:
      args["command"] == "report_change" and
        String.contains?(args["fingerprint"] || "", ":changed:approved:")
end

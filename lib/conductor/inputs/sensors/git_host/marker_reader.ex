defmodule Conductor.Inputs.Sensors.GitHost.MarkerReader do
  @moduledoc """
  Reads the marker comments of a Card for the GitHost Sensor (guides/architecture/modules.md, section 1;
  guides/architecture/card-lifecycle.md, section 5). It reads only the comments that Conductor's own account wrote, so
  a marker that another account writes, such as an Engineer's, is never a Fact.

  Its first marker is the code review (conductor#165): the newest review comment of the Card gives its `CodeReview`
  Fact.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CodeReview.Comment

  @doc "The newest code review of `card`, from the markers of Conductor's comments, or nil when the Card has none."
  @spec code_review(String.t()) ::
          {:ok, Conductor.Core.Facts.CodeReview.t() | nil} | {:error, term()}
  def code_review(card) do
    with {:ok, comments} <- GitHost.comments(card),
         do: {:ok, card |> Comment.reviews(comments) |> Enum.at(-1)}
  end
end

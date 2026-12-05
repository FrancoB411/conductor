defmodule Conductor.Inputs.Sensors.GitHost.MarkerReader do
  @moduledoc """
  Reads the marker comments of a Card for the GitHost Sensor (guides/architecture/modules.md, section 1;
  guides/architecture/card-lifecycle.md, section 5). It reads only the comments that Conductor's own account wrote, so
  a marker that another account writes, such as an Engineer's, is never a Fact.

  Its first marker is the code review (conductor#165): the newest review comment of the Card gives its `CodeReview`
  Fact, and the Score row of each review comment gives its `ReviewScores` Fact (conductor#210).
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.ReviewScores

  @doc """
  The newest code review of `card`, or nil, and the Score rows of all its reviews, from one read of Conductor's
  comments.
  """
  @spec read(String.t()) ::
          {:ok, %{review: Conductor.Core.Facts.CodeReview.t() | nil, scores: ReviewScores.t()}}
          | {:error, term()}
  def read(card) do
    with {:ok, comments} <- GitHost.comments(card),
         do:
           {:ok,
            %{
              review: card |> Comment.reviews(comments) |> Enum.at(-1),
              scores: %ReviewScores{card: card, scores: Comment.scores(comments)}
            }}
  end
end

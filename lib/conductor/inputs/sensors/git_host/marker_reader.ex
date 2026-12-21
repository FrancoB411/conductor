defmodule Conductor.Inputs.Sensors.GitHost.MarkerReader do
  @moduledoc """
  Reads the marker comments of a Card for the GitHost Sensor (guides/architecture/modules.md, section 1;
  guides/architecture/card-lifecycle.md, section 5). It reads only the comments that Conductor's own account wrote, so
  a marker that another account writes, such as an Engineer's, is never a Fact.

  Its first marker is the code review (conductor#165): the newest review comment of the Card gives its `CodeReview`
  Fact, and the Score row of each review comment gives its `ReviewScores` Fact (conductor#210). Its second marker is the
  search for the shortcut tags that the Card fixes (conductor#198): with the Card's text, the newest search gives its
  `Shortcuts` Fact. Its third marker is the approval of the Card and its reported changes (conductor#543): they give its
  approval marker Fact (`Conductor.Core.Approval.marker/2`).
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Approval
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.ReviewScores
  alias Conductor.Core.Facts.Shortcuts, as: ShortcutsFact
  alias Conductor.Core.Shortcuts

  @doc """
  The newest code review of `card`, or nil, the Score rows of all its reviews, its `Shortcuts` Fact from `body`, its
  text, and its approval marker Fact, from one read of Conductor's comments.
  """
  @spec read(String.t(), String.t()) ::
          {:ok,
           %{
             review: Conductor.Core.Facts.CodeReview.t() | nil,
             scores: ReviewScores.t(),
             shortcuts: ShortcutsFact.t(),
             approval: Approval.marker()
           }}
          | {:error, term()}
  def read(card, body) do
    with {:ok, comments} <- GitHost.comments(card),
         do:
           {:ok,
            %{
              review: card |> Comment.reviews(comments) |> Enum.at(-1),
              scores: %ReviewScores{card: card, scores: Comment.scores(comments)},
              shortcuts: Shortcuts.fact(card, body, comments),
              approval: Approval.marker(card, comments)
            }}
  end
end

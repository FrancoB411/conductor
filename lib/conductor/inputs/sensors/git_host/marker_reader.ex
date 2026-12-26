defmodule Conductor.Inputs.Sensors.GitHost.MarkerReader do
  @moduledoc """
  Reads the marker comments of a Card for the GitHost Sensor (guides/architecture/modules.md, section 1;
  guides/architecture/card-lifecycle.md, section 5). It reads only the markers that Conductor signed
  (`GitHost.markers/1`, conductor#760), so a marker that a session writes, copies or edits is never a Fact.

  Its first marker is the code review (conductor#165): the newest review comment of the Card gives its `CodeReview`
  Fact, and the Score row of each review comment gives its `ReviewScores` Fact (conductor#210). Its second marker is the
  search for the shortcut tags that the Card fixes (conductor#198): with the Card's text, the newest search gives its
  `Shortcuts` Fact. Its third marker is the approval of the Card and its reported changes (conductor#543): they give its
  approval marker Fact (`Conductor.Core.Approval.marker/3`). Each comment with a marker and no valid signature goes
  into its unsigned comments Fact (`t:unsigned/0`).
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Approval
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.ReviewScores
  alias Conductor.Core.Facts.Shortcuts, as: ShortcutsFact
  alias Conductor.Core.Shortcuts

  @typedoc """
  The unsigned comments Fact of a Card (conductor#760): the id of each comment with a marker of Conductor and no valid
  signature, [] for none. The TechLead's to-do list names each one (`Conductor.Core.ToDo.unsigned/2`).
  """
  @type unsigned :: %{card: String.t(), unsigned: [pos_integer()]}

  @doc """
  The newest code review of `card`, or nil, the Score rows of all its reviews, its `Shortcuts` Fact from `body`, its
  text, and its approval marker Fact, from one read of Conductor's signed markers and from `timeline`, the comments, the
  moves and the label changes of the Card (conductor#740, conductor#759), and its unsigned comments Fact.
  """
  @spec read(String.t(), String.t(), GitHost.timeline()) ::
          {:ok,
           %{
             review: Conductor.Core.Facts.CodeReview.t() | nil,
             scores: ReviewScores.t(),
             shortcuts: ShortcutsFact.t(),
             approval: Approval.marker(),
             unsigned: unsigned()
           }}
          | {:error, term()}
  def read(card, body, timeline) do
    with {:ok, %{texts: comments, unsigned: unsigned}} <- GitHost.markers(card),
         do:
           {:ok,
            %{
              review: Comment.newest(card, comments),
              scores: %ReviewScores{card: card, scores: Comment.scores(comments)},
              shortcuts: Shortcuts.fact(card, body, comments),
              approval: Approval.marker(card, comments, signed(timeline, comments)),
              unsigned: %{card: card, unsigned: unsigned}
            }}
  end

  # The timeline with only the comments that Conductor signed, so no other comment stands for the approval.
  defp signed(timeline, comments),
    do: Enum.reject(timeline, &(is_binary(&1[:comment]) and &1.comment not in comments))
end

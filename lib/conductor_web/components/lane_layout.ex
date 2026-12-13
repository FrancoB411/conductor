defmodule ConductorWeb.LaneLayout do
  @moduledoc """
  The layout of the dependency tray of the Engineers panel (conductor#453): which Cards stand left and right of the
  picked Card, and the part of the squared arrows that each Card draws. It is a pure function of the picked Card and
  the edges, so the server draws the arrows and the page needs no script to measure the Cards.

  An edge is `{waited_on, waiter}`: the waiter waits on the other Card. The Cards that the picked Card waits on stand
  left, the Cards that wait on it stand right, each side in the order of the edges and in the middle of the tray's
  height, as in the approved mockup.

  An arrow runs from a Card to the middle of the gap, then up or down to the height of the Card that waits, then on to
  it. The arrows of one side share their part in the gap: one vertical line from the middle of the first Card to the
  middle of the last. So each Card draws its own short line into the gap and its piece of the vertical line, which
  needs no measure: the first Card from its middle down, each middle Card its whole height, the last Card from its top
  to its middle, and a Card alone none. The picked Card stands in the middle of the tray, so the vertical line passes
  its middle, and it draws the short line from the gap to itself.
  """

  @compact_over 5

  @typedoc "The piece of the vertical line in the gap that a Card draws."
  @type piece :: :first | :middle | :last | :only

  @typedoc "The layout of the tray of one picked Card."
  @type t :: %{
          waits_on: [{term(), piece()}],
          waited_by: [{term(), piece()}],
          compact_in: boolean(),
          compact_out: boolean()
        }

  @doc """
  The layout of the tray of `picked`, from the edges `[{waited_on, waiter}]`: the Cards of each side, each with the
  piece of the vertical line that it draws.
  """
  @spec tray(term(), [{term(), term()}]) :: t()
  def tray(picked, edges) do
    waits_on = for {on, ^picked} <- edges, do: on
    waited_by = for {^picked, waiter} <- edges, do: waiter

    %{
      waits_on: with_pieces(waits_on),
      waited_by: with_pieces(waited_by),
      compact_in: length(waits_on) > @compact_over,
      compact_out: length(waited_by) > @compact_over
    }
  end

  defp with_pieces([one]), do: [{one, :only}]

  defp with_pieces(cards) do
    last = length(cards) - 1

    for {card, i} <- Enum.with_index(cards) do
      piece =
        cond do
          i == 0 -> :first
          i == last -> :last
          true -> :middle
        end

      {card, piece}
    end
  end
end

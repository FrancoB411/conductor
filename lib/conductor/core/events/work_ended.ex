defmodule Conductor.Core.Events.WorkEnded do
  @moduledoc """
  The Event the StateKeeper publishes when the work of a Card is over (conductor#58, conductor#464). `why` names the
  route (`Conductor.Core.Work.over/2`): the Card got to Done (`:done`), the Owner took it off the Board
  (`:off_board`), its issue is closed (`:closed`), or the StateKeeper holds no Facts of it (`:not_open`). It also holds
  whether the Card's Engineer runs, as the newest `Engineers` Fact names it.

  The StateKeeper publishes it when the work ends (`found?: false`), and again at each `Engineers` Fact that names a
  running Engineer of the Card (`found?: true`): the Engineer was found running after its work ended, such as at the
  first Poller pass after a restart, or after an end that Conductor missed. The CommandPicker picks the Stop Command
  from every such Event, whether the Engineer runs or not (`Conductor.Core.CommandPicker.stop/1`, conductor#478), and for a Card off the Board the EventBus
  first cancels the queued Commands of the Card.
  """

  @type why :: :done | :off_board | :closed | :not_open

  @type t :: %__MODULE__{card: String.t(), why: why(), engineer?: boolean(), found?: boolean()}

  @enforce_keys [:card, :why, :engineer?]
  defstruct [:card, :why, :engineer?, found?: false]
end

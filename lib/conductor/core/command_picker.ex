defmodule Conductor.Core.CommandPicker do
  @moduledoc """
  Picks the next Commands from each Event (guides/architecture/modules.md, section 5). The Event is its only input, and
  the Commands are its only output; the EventBus hands them to ObanUniqueJob, which drops a repeat.

  One Event gives up to three Commands:
  - the fix Command that the Event names, when it has a fingerprint (`:tell_engineer` only when CI failed on fewer
    than two commits of the pull request, so the Engineer never gets it with a Fresh Start for one Event; and
    `:merge_pull_request` only for a Card in Review, whose walk passed every Check before the merge; conductor#408).
    Each fix Command names every input it acts on (conductor#574), and ObanUniqueJob keys it by the hash of its name
    and those params, so it runs once for each input. MergePullRequest names the newest commit of the pull
    request (`:head`), so the GitHost merges the commit that CI checked. `:review_code` runs the code review of a Card in
    Build right after its first green CI (conductor#630), and again when a request to run `CodeReviewPassed` again sets
    a failed review aside (conductor#473), and names the commit it reviews (`:head`). `:find_shortcuts` searches the
    newest commit (`:head`) of a Card in Build for the shortcut tags that the Card lists (`:listed`, conductor#198). The `:notify_engineer` of a stale Epic test,
    for a Card in Build, tells the Engineer to update the Epic test (`input: "epic_test"`), only while CI failed on
    fewer than two commits, as `:tell_engineer`; it names the hash of the Scenarios of the Feature and of the Epic test
    (`:scenarios`, conductor#201). The `:fresh_start` of a failed code review, for a Card in Build, names the reviewed
    commit (`:review`), so the Engineer gets one for each failed review (conductor#165). `:tell_engineer` names the
    red commit (`:commit`, conductor#66);
  - `:fresh_start`, when CI failed on two or more commits of the Card's pull request and the Card is in Build, unless
    the fix is the Fresh Start of a failed code review, so the Engineer never gets two Fresh Starts for one Event.
    Neither it nor `:tell_engineer` comes while each failed job of the newest commit names an Owner step
    (`owner_step`, conductor#674): an Engineer gets a Fresh Start only for a failure it can fix. Its
    fingerprint is `<card>:fresh-start:<commit>`, with the newest failed commit, so the Engineer gets one Fresh Start
    for each failed commit after the first (guides/architecture/card-lifecycle.md, "The Fresh Start");
  - `:move_card`, when the Card's Stage is later than its Board column. It carries the column of the Stage
    (`:column`). Its fingerprint is `<card>:<stage>`, so a Card moves into the column of each Stage once. The move goes
    forward only, never back (guides/architecture/card-lifecycle.md, "Board sync").

  `pick/1` starts no Engineer: `admit/1` picks the start of each Engineer from the `BuildQueue` Event of each
  `Engineers` Fact, while fewer Engineers than the limit run (conductor#203), and the update of the next green branch
  of each repo to merge (conductor#548). `update/1` picks the update of a branch that conflicts with master
  (conductor#49). `back/1` picks the comment of a move back
  (conductor#59). `notify/1` picks the notice of a new Input to a Card's Engineer (conductor#57). `show/1` picks the
  Command of a change of a Card's open Stop (conductor#83). `unlabel/1` picks the removal of the `Building` label when
  a Card's Engineer stops while its work goes on (conductor#202). `close/1` picks the close of an Epic when the merge
  of a Card of the Epic meets it (conductor#201). `start_tech_lead/1` picks the start of the TechLead when its session
  is missing (conductor#291). `tell_tech_lead/1` picks the typing of the TechLead's to-do list when it got
  a new item that needs the TechLead to act (conductor#275, conductor#446). Only `show/1` picks a message to the Owner, and only for what the
  Owner ends (conductor#782).

  Each Command name comes from the one list of `Conductor.Core.CommandNames`. The laws of
  `test/laws/support/command_picker_laws.ex` hold for this code for every Event, and Lean checks their proofs
  (conductor#64). Lynx translates each function that `pick/1` calls into Lean, so the code avoids three things: a dot
  access such as `event.card`, which Elixir compiles to a call into its compiler; an interpolation such as `"\#{card}"`,
  which calls the String.Chars protocol; and `Enum`, whose clause for any Enumerable brings every Enumerable of the app.
  """

  alias Conductor.Core.CommandNames
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Roadmap

  @typedoc """
  A picked Command: its name, its Card, the fingerprint by which ObanUniqueJob drops a repeat, for the merge the
  commit it merges, for the move the column it moves the Card into, and for the Stop Command at the end of an Engineer
  whose work goes on, `label_only` (conductor#202). A fix Command carries `fix: true`: ObanUniqueJob keys it by the
  hash of its name and input params (`Conductor.Core.Fingerprinter.key/2`, conductor#574), and the fingerprint it carries
  until then only says that the fix runs.
  """
  @type command :: %{
          required(:command) => atom(),
          required(:card) => binary(),
          required(:fingerprint) => binary(),
          optional(:head) => binary(),
          optional(:column) => binary(),
          optional(:text) => binary(),
          optional(:input) => binary(),
          optional(:review) => binary(),
          optional(:ended) => boolean(),
          optional(:label_only) => true,
          optional(:epic) => binary() | nil,
          optional(:card_text) => binary() | nil,
          optional(:feature) => binary() | nil,
          optional(:checks) => [%{required(binary()) => binary()}],
          optional(:count) => pos_integer(),
          optional(:at) => binary(),
          optional(:commit) => binary(),
          optional(:master) => binary() | nil,
          optional(:listed) => [binary()],
          optional(:scenarios) => binary() | nil,
          optional(:fix) => true,
          optional(:again) => binary(),
          optional(:act) => binary(),
          optional(:title) => binary() | nil,
          optional(:once_in) => pos_integer()
        }

  # The seconds in which the same act of one Card sends the Owner one email (conductor#782).
  @once_in 24 * 3600

  # The Command names this module picks, each read from the one list when the module compiles.
  @start_engineer CommandNames.name!(:start_engineer)
  @merge_pull_request CommandNames.name!(:merge_pull_request)
  @tell_engineer CommandNames.name!(:tell_engineer)
  @fresh_start CommandNames.name!(:fresh_start)
  @move_card CommandNames.name!(:move_card)
  @report_change CommandNames.name!(:report_change)
  @redraw_roadmap CommandNames.name!(:redraw_roadmap)
  @stop_engineer CommandNames.name!(:stop_engineer)
  @review_code CommandNames.name!(:review_code)
  @report_delay CommandNames.name!(:report_delay)
  @post_checks CommandNames.name!(:post_checks)
  @find_shortcuts CommandNames.name!(:find_shortcuts)
  @notify_engineer CommandNames.name!(:notify_engineer)
  @update_branch CommandNames.name!(:update_branch)
  @close_epic CommandNames.name!(:close_epic)
  @start_tech_lead CommandNames.name!(:start_tech_lead)
  @tell_tech_lead CommandNames.name!(:tell_tech_lead)
  @restart_engineer CommandNames.name!(:restart_engineer)

  # Each Stage, its Board column, and its place in the order of the Stages. The places are written out, so the module
  # needs no Enum to count them, and stays within the limit of its dependencies.
  @columns [
    {:draft, "Draft", 0},
    {:build, "Build", 1},
    {:review, "Review", 2},
    {:done, "Done", 3}
  ]

  @doc """
  The Commands for `event`: its fix Command when it has a fingerprint, the Fresh Start, and the move to the column of
  its Stage.
  """
  @spec pick(CardChanged.t()) :: [command()]
  def pick(%CardChanged{} = event), do: fix(event) ++ fresh_start(event) ++ move(event)

  @doc """
  The Commands for `event`, a `BuildQueue` Event of an `Engineers` Fact or of a `BuildOrder` Fact (conductor#203;
  guides/architecture/card-lifecycle.md, "Which Card gets an Engineer"): `:start_engineer` for each of the top waiting
  Cards, the top Card of the Build column first, while fewer Engineers than the limit run. So the Commands never start
  more Engineers than the limit. The fingerprint is `<card>:start_engineer`, so a pass that picks the same top Card
  again before its Engineer runs adds no second start. `after_end/2` adds the end of the session that the start follows
  (conductor#654). StartEngineer starts nothing when an Engineer runs already.

  Then the merge queue (conductor#548; card-lifecycle.md, "Which Card merges next"): `:update_branch` for the head of the
  order of each repo of `merging` whose turn no Card holds, and none for any other Card. So each repo gets at most one
  update at a time, for its next green branch to merge. The update names the newest commit of the pull request
  (`:head`) and the newest commit of master that the branch lacks (`:master`), as `update/1` gives it, so ObanUniqueJob
  updates a branch once for each commit and master commit (conductor#574).

  `pick/1` does not call it, so the laws of `pick/1` stay as they are. The Event goes by its fields here, so the module
  stays within the limit of its dependencies.
  """
  @spec admit(%{
          waiting: [binary()],
          running: non_neg_integer(),
          limit: pos_integer(),
          merging: [
            %{
              repo: binary(),
              order: [
                %{
                  required(:card) => binary(),
                  required(:head) => binary(),
                  optional(:master) => binary() | nil
                }
              ],
              held: boolean()
            }
          ]
        }) :: [command()]
  def admit(%{waiting: waiting, running: running, limit: limit, merging: merging}),
    do: starts(waiting, limit - running) ++ updates(merging)

  # The update of the head of each repo's merge order whose turn no Card holds (conductor#548).
  defp updates([%{order: [%{card: card, head: head} = turn | _rest], held: false} | repos]),
    do: [
      %{
        command: @update_branch,
        card: card,
        fingerprint: head,
        head: head,
        master: master(turn),
        fix: true
      }
      | updates(repos)
    ]

  defp updates([_repo | repos]), do: updates(repos)
  defp updates([]), do: []

  # The newest commit of master that the branch of the Card in its turn lacks; nil in an entry that names none.
  defp master(%{master: master}), do: master
  defp master(_turn), do: nil

  # The start of each of the first `free` Cards of `waiting`.
  defp starts([card | rest], free) when free > 0,
    do: [
      %{command: @start_engineer, card: card, fingerprint: card <> ":start_engineer"}
      | starts(rest, free - 1)
    ]

  defp starts(_waiting, _free), do: []

  @doc """
  `commands`, the Commands of `admit/1` for `event`, a `BuildQueue` Event, with each start of an Engineer keyed by the
  session that it follows (`ends`, conductor#654): `<card>:start_engineer:<end>`, where the end is the job id of the
  Card's newest start that ran. The start of a Card whose Engineer never started keeps `<card>:start_engineer`. So
  ObanUniqueJob starts the Engineer once for each end of a session. `admit/1` stays as it is, so its laws and their
  proofs stay as they are; the EventBus calls both.

  It keys the stop of `stop/1` the same way (conductor#741): `<card>:stop_engineer:<start>`, where the start is the job
  id of a session that started after an earlier stop ran. The first stop of a Card keeps `<card>:stop_engineer`. So a
  second Engineer of a Card whose work is over gets a stop of its own, which ObanUniqueJob does not drop as a repeat.

      iex> Conductor.Core.CommandPicker.after_end(
      ...>   [%{command: :start_engineer, card: "c#1", fingerprint: "c#1:start_engineer"}],
      ...>   %{ends: %{"c#1" => "41"}}
      ...> )
      [%{command: :start_engineer, card: "c#1", fingerprint: "c#1:start_engineer:41"}]
      iex> Conductor.Core.CommandPicker.after_end(
      ...>   [%{command: :stop_engineer, card: "c#1", fingerprint: "c#1:stop_engineer"}],
      ...>   %{ends: %{"c#1" => "57"}}
      ...> )
      [%{command: :stop_engineer, card: "c#1", fingerprint: "c#1:stop_engineer:57"}]
  """
  @spec after_end([command()], %{
          required(:ends) => %{binary() => binary()},
          optional(atom()) => term()
        }) ::
          [command()]
  def after_end(commands, %{ends: ends}), do: for(command <- commands, do: keyed(command, ends))

  defp keyed(%{command: name, card: card, fingerprint: fingerprint} = command, ends)
       when name in [@start_engineer, @stop_engineer] do
    case ends do
      %{^card => ended} -> %{command | fingerprint: fingerprint <> ":" <> ended}
      _none -> command
    end
  end

  defp keyed(command, _ends), do: command

  @doc """
  The Command for `event`, a `CardChanged` whose fix is `:update_branch` with a fingerprint (conductor#49): it updates
  the branch of the Card's pull request from master, or tells the Engineer of a conflict. It names the newest commit of
  the pull request (`:head`) and the newest commit of master that the branch lacks (`:master`), so ObanUniqueJob runs
  it once for each commit and master commit (conductor#574). Only a
  stop at NoConflicts, or a request to run MasterCurrent again, gives such an Event: a plain stop at MasterCurrent has
  no fingerprint, and the merge queue of `admit/1` updates that branch in its turn (conductor#548). `pick/1` does not
  call it, so the laws of `pick/1` stay as they are; the EventBus calls both.
  """
  @spec update(CardChanged.t()) :: [command()]
  def update(%CardChanged{
        card: card,
        fix: :update_branch,
        fingerprint: fingerprint,
        head: head,
        behind: behind
      })
      when is_binary(fingerprint) and is_binary(head),
      do: [
        %{
          command: @update_branch,
          card: card,
          fingerprint: fingerprint,
          head: head,
          master: behind,
          fix: true
        }
      ]

  def update(%CardChanged{}), do: []

  @doc """
  The Command for `event`, a change of an input the Owner approved (conductor#84): `:report_change`, which writes the
  event's text on the Card. Its fingerprint is `<card>:changed:<key>`, so each change gets one comment.
  `pick/1` does not call it, so the laws of `pick/1` stay as they are.
  """
  @spec report(InputChanged.t()) :: [command()]
  def report(%InputChanged{card: card, key: key, text: text}),
    do: [
      %{command: @report_change, card: card, fingerprint: card <> ":changed:" <> key, text: text}
    ]

  @doc """
  The Command for `event`, a `MovedBack` Event: a Check that failed moved the Card back to an earlier Stage
  (conductor#59). `:report_change` writes the Reason of the move back on the Card (`:text`). Its fingerprint is
  `<card>:moved-back:<stage>:<commit>`, so each move back to a Stage gets one comment for each commit. `pick/1` does not
  call it, so the laws of `pick/1` stay as they are. The Event goes by its fields here, so the module stays within the
  limit of its dependencies.
  """
  @spec back(%{card: binary(), to: atom(), head: binary() | nil, reason: binary()}) :: [command()]
  def back(%{card: card, to: to, head: head, reason: reason}),
    do: [
      %{
        command: @report_change,
        card: card,
        fingerprint: card <> ":moved-back:" <> Atom.to_string(to) <> ":" <> (head || "none"),
        text: reason
      }
    ]

  @doc """
  The Command for `event`, an `InputArrived` Event: a new Input of a Card in Build (conductor#57). `:notify_engineer`
  types the notice of the event's kind of Input (`:input`) with its detail (`:text`) into the session of the Card's
  Engineer, between its turns. Its fingerprint is
  `<card>:input:<key>`, so the Engineer hears of each Input once. `pick/1` does not call it, so the laws of `pick/1`
  stay as they are. The Event goes by its fields here, so the module stays within the limit of its dependencies.
  """
  @spec notify(%{card: binary(), key: binary(), input: binary(), detail: binary()}) :: [
          command()
        ]
  def notify(%{card: card, key: key, input: input, detail: detail}),
    do: [
      %{
        command: @notify_engineer,
        card: card,
        fingerprint: card <> ":input:" <> key,
        input: input,
        text: detail
      }
    ]

  @doc """
  The Command for `event`, a `ChecksRan` Event: the Checks that a walk ran on a Card's pull request (conductor#54).
  `:post_checks` posts each result on the newest commit (`:head`) as one commit status, and carries each Check by name
  with its result (`:checks`). Its fingerprint is `<card>:checks:<commit>:<hash of the results>`, so ObanUniqueJob
  posts each set of results once for each commit. `pick/1` does not call it, so the laws of `pick/1` stay as they are.
  The Event goes by its fields here, so the module stays within the limit of its dependencies.

  An Event with a `warning`, a failed `Shipped` on a merge commit (conductor#514), also gives `:report_change`, which
  writes the warning on the Card. Its fingerprint is `<card>:shipped-red:<commit>:<hash>`, so the Card gets one warning
  for each merge commit and set of red statuses.
  """
  @spec post(%{
          required(:card) => binary(),
          required(:head) => binary(),
          required(:checks) => [map()],
          required(:hash) => binary(),
          optional(:warning) => binary() | nil
        }) :: [command()]
  def post(%{card: card, head: head, checks: checks, hash: hash} = event),
    do: [
      %{
        command: @post_checks,
        card: card,
        fingerprint: card <> ":checks:" <> head <> ":" <> hash,
        head: head,
        checks: checks
      }
      | warn(event)
    ]

  # The warning of a failed Shipped on the Card (conductor#514); none for an Event with no warning.
  defp warn(%{card: card, head: head, hash: hash, warning: warning}) when is_binary(warning),
    do: [
      %{
        command: @report_change,
        card: card,
        fingerprint: card <> ":shipped-red:" <> head <> ":" <> hash,
        text: warning
      }
    ]

  defp warn(_event), do: []

  @doc """
  The Command for `event`, a change of the dependencies of the open Cards (conductor#73): `:redraw_roadmap`, which
  writes the newly drawn graph to the roadmap graph file, or none when its branch holds that text already. Its Card is
  `roadmap`, and its fingerprint is the hash of the new text and of the commit that last changed the file on its branch.
  So ObanUniqueJob drops a repeat while that commit stays, and the same graph drawn again after a later write, such as
  an arrow that comes, goes and comes back, still gets its Command. `pick/1` does not call it, so the laws of `pick/1`
  stay as they are.
  """
  @spec redraw(DependenciesChanged.t()) :: [command()]
  def redraw(%DependenciesChanged{dependencies: dependencies}) do
    case Roadmap.redraw(dependencies) do
      :drawn ->
        []

      {text, fingerprint} ->
        [%{command: @redraw_roadmap, card: "roadmap", fingerprint: fingerprint, text: text}]
    end
  end

  @doc """
  The Command for `event`, the end of a Card's work (conductor#58): `:stop_engineer`, which ends the Card's Engineer
  when it runs and then deletes the Card's Linux user. Every `WorkEnded` gives it, whether the Engineer runs or not, so
  no user outlives its Card (conductor#478; test/laws/every_work_end_deletes_the_user_test.exs). Its fingerprint is
  `<card>:stop_engineer`, and `after_end/2` adds a session that started after an earlier stop (conductor#741). So
  ObanUniqueJob ends each session once, however many Events of the Card come. `pick/1` does not call it, so the laws of
  `pick/1` stay as they are.
  """
  @spec stop(WorkEnded.t()) :: [command()]
  def stop(%WorkEnded{card: card}),
    do: [%{command: @stop_engineer, card: card, fingerprint: card <> ":stop_engineer"}]

  @doc """
  The Command for `event`, a Card whose work goes on with no running Engineer (conductor#202, conductor#538):
  `:stop_engineer` with `label_only: true`, which ends no Engineer and only removes the Card's `Building` label. Its
  fingerprint is `<card>:engineer-ended:<end>`, where the end names a change of the Card's issue, so ObanUniqueJob
  removes the label once for each change of the issue, and drops the repeats of the later Poller passes. `pick/1` does not call it, so the laws of `pick/1` stay as they are. The Event goes by its
  fields here, so the module stays within the limit of its dependencies.
  """
  @spec unlabel(%{card: binary(), ended: binary()}) :: [command()]
  def unlabel(%{card: card, ended: ended}),
    do: [
      %{
        command: @stop_engineer,
        card: card,
        label_only: true,
        fingerprint: card <> ":engineer-ended:" <> ended
      }
    ]

  @doc """
  The Command for `event`, a `TechLeadMissing` Event (conductor#291): `:start_tech_lead`, which starts the TechLead when
  no session of it runs. Its key is `tech-lead`, which is no Card, and its fingerprint is `tech-lead:start:<since>`,
  with the time the TechLead went missing, so ObanUniqueJob starts it once for each absence. `pick/1` does not call
  it, so the laws of `pick/1` stay as they are. The Event goes by its fields here, so the module stays within the
  limit of its dependencies.
  """
  @spec start_tech_lead(%{since: binary()}) :: [command()]
  def start_tech_lead(%{since: since}),
    do: [
      %{command: @start_tech_lead, card: "tech-lead", fingerprint: "tech-lead:start:" <> since}
    ]

  @doc """
  The Command for `event`, a `ToDoChanged` Event (conductor#275): `:tell_tech_lead`, which types the TechLead's whole
  to-do list (`:text`, with `:count` items, as it was at `:at`) into the TechLead's session between turns. Its key is `tech-lead`, which is
  no Card, and its fingerprint is the list's fingerprint, so ObanUniqueJob types each list once, also after a restart.
  `pick/1` does not call it, so the laws of `pick/1` stay as they are. The Event goes by its fields here, so the module
  stays within the limit of its dependencies.
  """
  @spec tell_tech_lead(%{
          fingerprint: binary(),
          count: pos_integer(),
          text: binary(),
          at: binary()
        }) ::
          [command()]
  def tell_tech_lead(%{fingerprint: fingerprint, count: count, text: text, at: at}),
    do: [
      %{
        command: @tell_tech_lead,
        card: "tech-lead",
        fingerprint: fingerprint,
        count: count,
        text: text,
        at: at
      }
    ]

  @doc """
  The Command for `event`, an `EpicMet` Event: the merge of a Card of an open Epic whose Epic test passes on the merged
  commit (conductor#201). `:close_epic` closes the Epic (`:epic`) with one comment that names the Card and the merged
  commit (`:head`). Its fingerprint is `<card>:close-epic:<epic>`, so each merge closes its Epic once. `pick/1` does
  not call it, so the laws of `pick/1` stay as they are. The Event goes by its fields here, so the module stays within
  the limit of its dependencies.
  """
  @spec close(%{card: binary(), epic: binary(), head: binary()}) :: [command()]
  def close(%{card: card, epic: epic, head: head}),
    do: [
      %{
        command: @close_epic,
        card: card,
        fingerprint: card <> ":close-epic:" <> epic,
        epic: epic,
        head: head
      }
    ]

  @doc """
  The Command for `event`, a change of a Card's open Stop that the Owner must see (conductor#83):

  - `:delayed` of a Stop that the Owner ends (`ender` is `owner`, `Conductor.Core.Stops.ender/1`, conductor#650):
    `:report_delay`, which sends the Owner one email whose first line is the one act of the Owner (`:act`,
    `Conductor.Core.Stops.act/2`), with the Event's comment. Its fingerprint is `<card>:act:<act>`, and
    ObanUniqueJob drops a repeat for 24 hours (`:once_in`, conductor#782). So a Card that changes and still waits on the
    same act sends no second email, and a new question sends its own. A Delay of any other ender alerts no one by email:
    it stays on the TechLead's to-do list, which a machine's Delay makes the TechLead read
    (`Conductor.Core.Stops.needs_action?/1`).
  - `:not_acknowledged`: `:report_delay` with the Event's act and comment, for the items that the TechLead did not see in
    time (conductor#275). Its key is `tech-lead`, which is no Card, and its fingerprint is
    `tech-lead:not-acknowledged:<time>`. `Conductor.Core.ToDoReads` gives one such Event in 6 hours at most.
  - `:shown` of a `logged-out` Stop that Conductor ends (conductor#564): `:restart_engineer`, whose start writes the
    Claude login again. Its fingerprint is `<card>:logged-out:<stop id>`, so each Stop gives one restart at most, and
    a login that fails again after it gives a Stop that the TechLead ends, with no restart.
  - Each other `:shown`, and `:ended`: no Command. The Progress page shows the state of each Card (conductor#182), so
    Conductor writes no label on the Board.

  ObanUniqueJob drops a repeat, such as the Event of an open Stop again after a restart. `pick/1` does not call it, so
  the laws of `pick/1` stay as they are.
  """
  @spec show(StopChanged.t()) :: [command()]
  def show(%StopChanged{
        card: card,
        change: :delayed,
        ender: "owner",
        act: act,
        title: title,
        comment: comment
      }),
      do: [
        %{
          command: @report_delay,
          card: card,
          fingerprint: "#{card}:act:#{act}",
          once_in: @once_in,
          act: act,
          title: title,
          text: comment
        }
      ]

  def show(%StopChanged{
        card: card,
        change: :not_acknowledged,
        ender: "owner",
        at: at,
        act: act,
        title: title,
        comment: comment
      }),
      do: [
        %{
          command: @report_delay,
          card: card,
          fingerprint: "#{card}:not-acknowledged:#{at}",
          act: act,
          title: title,
          text: comment
        }
      ]

  def show(%StopChanged{
        card: card,
        stop: stop,
        change: :shown,
        cause: "logged-out",
        ender: "conductor"
      }),
      do: [%{command: @restart_engineer, card: card, fingerprint: "#{card}:logged-out:#{stop}"}]

  def show(%StopChanged{}), do: []

  @doc """
  `commands` with the Card text and the Epic of their Card from `event`, which holds them from the Facts
  (`Conductor.Core.Facts.card_text_and_epic/1`, conductor#526): a `CardChanged` or a `StopChanged` holds those of its
  own Card, and a `BuildQueue` those of each waiting Card (`card_texts`). The EventBus calls it on the Commands of each
  of them, and `CheckRanAgain` on its fix. So each Command reads the text that the Checks passed, and none reads the
  Card or its milestone from the GitHost (guides/architecture/boundary.md, rule 4). Each Command gets only what it
  reads:

  - the start, the restart and the Fresh Start of an Engineer: the Card text and the Epic with its Feature, for the
    first prompt;
  - the code review and the search for shortcut tags: the Card text;
  - the notice of a stale Epic test: the Epic.

  A Card that `event` does not name gets nil for each. The values are context, not input of a fix: no Command module
  declares them as its `input`, so no key of ObanUniqueJob holds them (conductor#574), and an edit of the Card text
  runs no fix again. `pick/1` does not call it, so the laws of `pick/1` stay as they are.
  """
  @spec with_card_text([command()], map()) :: [command()]
  def with_card_text(commands, %{card_texts: texts}),
    do: for(%{card: card} = command <- commands, do: with_texts(command, texts_of(texts, card)))

  def with_card_text(commands, %{card: card, card_text: _text, epic: _epic, feature: _f} = event),
    do: with_card_text(commands, %{card_texts: %{card => event}})

  @doc """
  `commands` with the newest commit of master that the branch lacks (`:master`) in the merge of `event`, a `CardChanged`
  (conductor#777): nil for a branch that has the newest master. MergePullRequest merges a branch behind master only when
  this commit is there, as only then the walk found that the Card needs no second CI run. It is context, not input: no
  key of ObanUniqueJob holds it. `pick/1` does not call it, so the laws of `pick/1` stay as they are.

      iex> merge = %{command: :merge_pull_request, card: "c#1", fingerprint: "f", head: "abc"}
      iex> Conductor.Core.CommandPicker.with_master([merge], %{behind: "m2"})
      [%{command: :merge_pull_request, card: "c#1", fingerprint: "f", head: "abc", master: "m2"}]
      iex> Conductor.Core.CommandPicker.with_master([%{merge | command: :move_card}], %{behind: "m2"})
      [%{command: :move_card, card: "c#1", fingerprint: "f", head: "abc"}]
  """
  @spec with_master([command()], %{
          required(:behind) => binary() | nil,
          optional(atom()) => term()
        }) ::
          [command()]
  def with_master(commands, %{behind: behind}),
    do: for(command <- commands, do: merge_with(command, behind))

  # The key goes in with a comprehension, as in `with_texts/2`.
  defp merge_with(%{command: @merge_pull_request} = command, behind),
    do: for(pair <- [master: behind], into: command, do: pair)

  defp merge_with(command, _behind), do: command

  # The Card text, the Epic and the Feature of `card` in `texts`; nil for each of a Card that `texts` does not name.
  defp texts_of(texts, card) do
    case texts do
      %{^card => %{card_text: card_text, epic: epic, feature: feature}} ->
        {card_text, epic, feature}

      _none ->
        {nil, nil, nil}
    end
  end

  # `command` with the values of `texts` that it reads. The keys go in with a comprehension, so the module needs no
  # Map to add them, and stays within the limit of its dependencies.
  defp with_texts(%{command: name} = command, {card_text, epic, feature})
       when name in [@start_engineer, @restart_engineer, @fresh_start],
       do:
         for(
           pair <- [card_text: card_text, epic: epic, feature: feature],
           into: command,
           do: pair
         )

  defp with_texts(%{command: name} = command, {card_text, _epic, _feature})
       when name in [@review_code, @find_shortcuts],
       do: for(pair <- [card_text: card_text], into: command, do: pair)

  defp with_texts(%{command: @notify_engineer, input: "epic_test"} = command, {_text, epic, _f}),
    do: for(pair <- [epic: epic], into: command, do: pair)

  defp with_texts(command, _texts), do: command

  # Each fix Command carries `fix: true` and every input it acts on as its params (conductor#574), so ObanUniqueJob keys
  # it by the hash of its name and input params (`Conductor.Core.Fingerprinter.key/2`) and runs it once for each input.
  # Its module declares which params are its input (`use Conductor.Command, input:`); each other param is context. The
  # hash cannot run here: Lynx translates each function that `pick/1` calls, and models no SHA-256. Each commit comes
  # from the Event's `head`.

  # Only ReviewToDone's PullRequestMerged names the merge, so only a Card in Review gets it (conductor#103).
  defp fix(%CardChanged{
         card: card,
         stage: :review,
         fix: :merge_pull_request,
         fingerprint: fingerprint,
         head: head
       })
       when is_binary(fingerprint),
       do: [
         %{
           command: @merge_pull_request,
           card: card,
           fingerprint: fingerprint,
           head: head,
           fix: true
         }
       ]

  # The code review of the newest commit, in Build, where CodeReviewPassed stops a Card right after its first green CI
  # (conductor#165, conductor#630), and where a request to run it again sets a failed review aside (conductor#473).
  defp fix(%CardChanged{
         card: card,
         stage: :build,
         fix: :review_code,
         fingerprint: fingerprint,
         head: head
       })
       when is_binary(fingerprint) and is_binary(head),
       do: [review(card, fingerprint, head)]

  # The search for the shortcut tags that the Card fixes, for a Card in Build only (conductor#198, conductor#630): it
  # searches the newest commit of the pull request (`:head`) for the listed tags (`:listed`).
  defp fix(%CardChanged{
         card: card,
         stage: :build,
         fix: :find_shortcuts,
         fingerprint: fingerprint,
         head: head,
         listed: listed
       })
       when is_binary(fingerprint),
       do: [
         %{
           command: @find_shortcuts,
           card: card,
           fingerprint: fingerprint,
           head: head,
           listed: listed,
           fix: true
         }
       ]

  # The notice of a stale Epic test, for a Card in Build only (conductor#201): the Engineer updates the Epic test. It
  # names the hash of the Scenarios of the Feature and of the Epic test (`:scenarios`), so the Engineer hears once for
  # each. As the tell of a red CI, it comes only while CI failed on fewer than two commits: from the second, the Fresh
  # Start gives the first prompt again, which holds the Epic's Feature, so an Event never gives more than three
  # Commands.
  defp fix(%CardChanged{
         card: card,
         stage: :build,
         fix: :notify_engineer,
         fingerprint: fingerprint,
         scenarios: scenarios,
         failed_commits: failed
       })
       when is_binary(fingerprint) and length(failed) < 2,
       do: [
         %{
           command: @notify_engineer,
           card: card,
           fingerprint: fingerprint,
           input: "epic_test",
           text: card,
           scenarios: scenarios,
           fix: true
         }
       ]

  # The Fresh Start of a failed code review, for a Card in Build only (conductor#165): ReviewNotFailed stops the Card
  # only for a failed review of the newest commit, so the reviewed commit is `head`.
  defp fix(%CardChanged{
         card: card,
         stage: :build,
         fix: :fresh_start,
         fingerprint: fingerprint,
         head: head
       })
       when is_binary(fingerprint) and is_binary(head),
       do: [
         %{command: @fresh_start, card: card, fingerprint: fingerprint, review: head, fix: true}
       ]

  # The Fresh Start of two or more red commits replaces the prompt of a red CI (guides/architecture/card-lifecycle.md).
  # A red CI whose failed jobs each name an Owner step waits on the Owner: the Engineer gets no prompt (conductor#674).
  defp fix(%CardChanged{
         card: card,
         fix: :tell_engineer,
         fingerprint: fingerprint,
         head: head,
         failed_commits: failed,
         owner_step: nil
       })
       when is_binary(fingerprint) and is_binary(head) and length(failed) < 2,
       do: [
         %{command: @tell_engineer, card: card, fingerprint: fingerprint, commit: head, fix: true}
       ]

  defp fix(%CardChanged{}), do: []

  # The code review of `head`.
  defp review(card, fingerprint, head),
    do: %{command: @review_code, card: card, fingerprint: fingerprint, head: head, fix: true}

  # The Fresh Start of a failed code review comes from the fix, so the Event gives one Fresh Start only. An Engineer
  # gets a Fresh Start only for a failure it can fix: none while each failed job names an Owner step (conductor#674).
  defp fresh_start(%CardChanged{
         card: card,
         stage: :build,
         fix: fix,
         failed_commits: [_first, _second | _] = failed,
         owner_step: nil
       })
       when fix != :fresh_start,
       do: [
         %{
           command: @fresh_start,
           card: card,
           fingerprint: card <> ":fresh-start:" <> List.last(failed)
         }
       ]

  defp fresh_start(%CardChanged{}), do: []

  defp move(%CardChanged{card: card, stage: stage, column: column}) do
    if later?(stage, column),
      do: [
        %{
          command: @move_card,
          card: card,
          fingerprint: card <> ":" <> Atom.to_string(stage),
          column: column_of(stage)
        }
      ],
      else: []
  end

  @doc """
  True when `stage` comes after `column` in the one order of the Stages and their columns (`@columns`): the
  CommandPicker then moves the Card to the column of its Stage. False for a column of no Stage, or one the Board Sensor
  has not read, and for a Stage that is not one of the four (conductor#525). The first walk of each Card after a start
  publishes its `CardChanged`, so a Card whose Stage is later than its column moves then (conductor#545).

      iex> Conductor.Core.CommandPicker.later?(:review, "Build")
      true
      iex> Conductor.Core.CommandPicker.later?(:build, "Review")
      false
  """
  @spec later?(atom(), String.t() | nil) :: boolean()
  def later?(stage, column) do
    case {stage_rank(stage), column_rank(column)} do
      {stage_rank, column_rank} when is_integer(stage_rank) and is_integer(column_rank) ->
        stage_rank > column_rank

      _no_rank ->
        false
    end
  end

  @doc """
  The Board column of each Stage from `from` to `to`, both in, in the one order of the Stages and their columns
  (`@columns`), as `later?/2` reads it. Empty when `to` comes before `from`. Each module that names Board columns reads
  them here (conductor#587), so a new or renamed column changes `@columns` only.

      iex> Conductor.Core.CommandPicker.columns(:build, :review)
      ["Build", "Review"]
      iex> Conductor.Core.CommandPicker.columns(:draft, :review)
      ["Draft", "Build", "Review"]
  """
  @spec columns(atom(), atom()) :: [String.t()]
  # One clause for each two Stages, made from @columns, as for `column_of/1` below.
  for {from, _from_column, first} <- @columns, {to, _to_column, last} <- @columns do
    def columns(unquote(from), unquote(to)),
      do: unquote(for {_stage, column, rank} <- @columns, rank >= first, rank <= last, do: column)
  end

  # The column of each Stage, and the place of each Stage and of each column in the order of the Stages: one function
  # clause for each, made from @columns.
  for {stage, column, _rank} <- @columns,
      do: defp(column_of(unquote(stage)), do: unquote(column))

  for {stage, _column, rank} <- @columns, do: defp(stage_rank(unquote(stage)), do: unquote(rank))

  defp stage_rank(_stage), do: nil

  for {_stage, column, rank} <- @columns,
      do: defp(column_rank(unquote(column)), do: unquote(rank))

  defp column_rank(_column), do: nil
end

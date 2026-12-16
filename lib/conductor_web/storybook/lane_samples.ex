# The sample data of the stories of the Engineers panel (conductor#453): the two data sets of the approved mockup,
# test/visual/designs/progress-lanes.html. Only where phoenix_storybook is loaded, as ConductorWeb.Storybook.
if Code.ensure_loaded?(PhoenixStorybook) do
  defmodule ConductorWeb.Storybook.LaneSamples do
    @moduledoc """
    The two data sets of the approved mockup of the Engineers panel, as the assigns of `ConductorWeb.LaneComponents`:
    `:usability` (the two Usability milestones, 2026-12-12 2:48 PM) and `:parity` (the Feature parity milestone,
    replayed from Gitea as of Dec 5, 9:10 AM).

    Each function takes `pill`, the function that gives the word and the kind of the pill of a state: the stories pass
    `Conductor.Core.Stops.pill/1`, as the page will. The web layer calls no Core, so the stories, which may, hand it in.
    """

    # The state of each Card of the mockup's data, as a state of `Conductor.Core.Stops.pill/1`.
    @states %{
      "working" => :working,
      "ci" => "ci-running",
      "blocked" => "blocked",
      "draft" => :draft,
      "done" => :done
    }

    @typedoc "The function that gives the word and the kind of the pill of a state, such as `Stops.pill/1`."
    @type pill :: (term() -> {String.t(), atom()})

    @doc "The Lanes of a data set, from the bottom of the stack to the top."
    @spec lanes(:usability | :parity, pill()) :: [map()]
    def lanes(set, pill) do
      data = data(set)
      for id <- data.lanes, do: lane(id, data.cards[id], pill)
    end

    @doc "The id of the Lane on top: the picked Card of the data set."
    @spec top(:usability | :parity) :: String.t()
    def top(set), do: dom_id(data(set).picked)

    @doc "The assigns of `dependency_tray/1` for the picked Card of a data set, or for `picked`."
    @spec tray(:usability | :parity, pill(), String.t() | nil) :: map()
    def tray(set, pill, picked \\ nil) do
      data = data(set)
      picked = picked || data.picked
      milestone = milestone_of(set, picked)
      mine = for {id, _card} <- data.cards, milestone_of(set, id) == milestone, do: id

      %{
        milestone: milestone(data, milestone, mine),
        picked: graph_card(set, picked, milestone, data.cards[picked], pill),
        cards:
          Map.new(data.cards, fn {id, card} ->
            {id, graph_card(set, id, milestone, card, pill)}
          end),
        edges: for([on, waiter] <- data.edges, do: {on, waiter}),
        drafts: drafts(data, mine)
      }
    end

    @doc """
    The assigns of `milestone_graph/1` for the milestone of the picked Card of a data set (conductor#476): each Card of
    the milestone, a Card in Done closed, and each Card of another milestone that one of them waits on.
    """
    @spec milestone_graph(:usability | :parity, pill()) :: map()
    def milestone_graph(set, pill) do
      data = data(set)
      milestone = milestone_of(set, data.picked)
      mine = for {id, _card} <- data.cards, milestone_of(set, id) == milestone, do: id

      ConductorWeb.MilestoneGraph.of(held(data, mine), %{
        picked: data.picked,
        milestone: milestone(data, milestone, mine),
        running: Map.new(data.lanes, &{&1, pill.(Map.fetch!(@states, data.cards[&1].s))}),
        number: &short/1,
        draft: pill.(:draft),
        done: pill.(:done),
        other_blockers: other_blockers(set, data, milestone)
      })
    end

    # Each Card of the milestone, a Card in Done closed, with the Cards it waits on. A Card that an edge names and the
    # data set lacks is a closed Card of the milestone: the mockup keeps only the open ones.
    defp held(data, mine) do
      closed =
        for [on, _waiter] <- data.edges, not Map.has_key?(data.cards, on), uniq: true, do: on

      Map.new(mine, fn id ->
        card = data.cards[id]

        {id,
         %{title: card.t, open: card.s != "done", blockers: for([on, ^id] <- data.edges, do: on)}}
      end)
      |> Map.merge(Map.new(closed, &{&1, %{title: "Done: #{&1}", open: false, blockers: []}}))
    end

    # Each Card of another milestone, with the name of its milestone.
    defp other_blockers(set, data, milestone),
      do:
        for(
          {id, card} <- data.cards,
          milestone_of(set, id) != milestone,
          into: %{},
          do: {id, %{title: card.t, milestone: milestone_of(set, id)}}
        )

    defp milestone(data, name, mine) do
      %{
        name: name,
        href: "#",
        closed: Enum.count(mine, &(data.cards[&1].s == "done")),
        total: length(mine),
        running: Enum.count(mine, &(&1 in data.lanes))
      }
    end

    # The Draft Cards of the milestone, ready or waiting on another Card.
    defp drafts(data, mine) do
      chips = for id <- data.queue, id in mine, do: {data.cards[id].s, chip(id, data.cards[id])}

      %{
        ready: for({s, chip} <- chips, s != "blocked", do: chip),
        waiting: for({"blocked", chip} <- chips, do: chip)
      }
    end

    defp lane(id, card, pill) do
      %{
        id: dom_id(id),
        number: short(id),
        title: card.t,
        pill: pill.(Map.fetch!(@states, card.s)),
        time: card.time,
        eta: card[:eta],
        waits_on: card[:note],
        timing: timing(card),
        now: card.now,
        since: card.since,
        description: card.d,
        href: "#",
        pr: card.pr,
        pr_href: "#"
      }
    end

    defp timing(%{delayed: true}), do: :delayed
    defp timing(%{late: true}), do: :late
    defp timing(_card), do: :on_time

    defp graph_card(set, id, milestone, card, pill) do
      other = milestone_of(set, id)

      %{
        id: id,
        number: short(id),
        title: card.t,
        pill: pill.(Map.fetch!(@states, card.s)),
        why: card[:why],
        other: if(other != milestone, do: other)
      }
    end

    defp chip(id, card), do: %{id: id, number: short(id), title: card.t}

    defp short("conductor" <> number), do: number
    defp short("Dendral-Platform" <> rest), do: "platform" <> rest

    defp dom_id(id), do: id |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "-")

    defp milestone_of(:parity, _id), do: "Feature parity · conductor"
    defp milestone_of(:usability, "conductor#" <> _), do: "Usability · conductor"
    defp milestone_of(:usability, _id), do: "Usability · platform"

    defp data(:usability) do
      %{
        picked: "Dendral-Platform#758",
        lanes: ["conductor#446", "conductor#447", "conductor#448", "Dendral-Platform#758"],
        queue: [
          "conductor#449",
          "conductor#425",
          "conductor#427",
          "Dendral-Platform#762",
          "Dendral-Platform#760",
          "Dendral-Platform#761",
          "Dendral-Platform#763"
        ],
        edges: [
          ["conductor#449", "Dendral-Platform#758"],
          ["Dendral-Platform#758", "Dendral-Platform#760"],
          ["Dendral-Platform#758", "Dendral-Platform#763"],
          ["conductor#425", "conductor#427"]
        ],
        cards: %{
          "Dendral-Platform#758" => %{
            now: "Waiting: a required check that never runs · card #449 lets it merge",
            t:
              "The Owner runs make tunnels as any user on any machine; it keeps each tunnel that is up and starts each missing one",
            s: "blocked",
            d:
              "make tunnels and make team work for the Owner's own user on the ThinkPad and the workstation. Every check that ran passed; Conductor still waits on a Visual landing job that never runs on this PR.",
            time: "1h 21m",
            since: "38m",
            note: "#449",
            delayed: true,
            pr: "PR 762"
          },
          "conductor#446" => %{
            now: "Fixing: code scan failed (mint and decimal advisories)",
            t:
              "Conductor types into the TechLead's chat only an item that the TechLead must act on, so the Owner's chat stays quiet while CI runs",
            s: "working",
            d:
              "A \"waiting on CI\" item and an Engineer's progress report stay on the to-do list. The chat only gets an item that needs action. The Engineer is fixing a failed code scan.",
            time: "48m",
            since: "14m",
            eta: "3:15 PM",
            pr: "PR 451"
          },
          # Past its ETA in the stories, so the stack shows each timing (the Card's scenario "The stacked Lane cards").
          "conductor#447" => %{
            now: "Waiting: CI on commit b136ff51",
            t:
              "The Owner grants the move the TechLead just offered by typing \"yes\" or \"go\", or a short form such as \"build 446\"",
            s: "ci",
            d:
              "The TechLead's reply asks \"Start card <n>: <title>?\"; \"yes\" or \"build 447\" grants it. No model reads the grant.",
            time: "46m",
            since: "7m",
            eta: "2:40 PM",
            late: true,
            pr: "PR 452"
          },
          "conductor#448" => %{
            now: "Waiting: a free CI runner",
            t:
              "The Stop hook accepts a short \"card <n>\" once the same reply named that Card with its title, so the Owner never sees a reply twice",
            s: "ci",
            d:
              "The reply scan collects the Cards named in full first, then lets a later \"card 448\" of the same number pass.",
            time: "45m",
            since: "9m",
            eta: "3:10 PM",
            pr: "PR 450"
          },
          "conductor#449" => %{
            why: "In Draft: waits for Go",
            t:
              "Conductor requires a CI job only when it runs on the pull request, so a job with a paths filter no longer blocks a PR that does not touch those paths",
            s: "draft"
          },
          "conductor#427" => %{
            why: "Waits on #425",
            t:
              "The Progress page draws the dependency graph of a milestone's open Cards with squared lines that fit a phone screen",
            s: "draft"
          },
          "conductor#425" => %{
            why: "In Draft: waits for Go",
            t:
              "The milestone of the GitHost is the Epic, so the Owner groups Cards in a milestone and Conductor closes the milestone when its Epic test passes",
            s: "draft"
          },
          "Dendral-Platform#762" => %{
            why: "In Draft: waits for Go",
            t:
              "The Owner opens every platform service by name from any of the Owner's devices, over one private network with no tunnels",
            s: "draft"
          },
          "Dendral-Platform#760" => %{
            why: "Waits on platform#758",
            t:
              "The memory connector is live, so the Owner's phone, Claude Desktop, Duet and every Claude Code session share one memory vault",
            s: "draft"
          },
          "Dendral-Platform#761" => %{
            why: "In Draft: waits for Go",
            t:
              "Every machine of the Owner's loads the same current keys from Vaultwarden, so a key changed once works everywhere",
            s: "draft"
          },
          "Dendral-Platform#763" => %{
            why: "Waits on platform#758",
            t:
              "The Owner types dendral on any machine, in any folder, and sees every command the Owner can run",
            s: "draft"
          }
        }
      }
    end

    defp data(:parity) do
      %{
        name: "Feature parity · conductor",
        closed: 14,
        picked: "conductor#219",
        lanes: [
          "conductor#212",
          "conductor#222",
          "conductor#127",
          "conductor#302",
          "conductor#132",
          "conductor#219"
        ],
        queue: [
          "conductor#46",
          "conductor#49",
          "conductor#57",
          "conductor#81",
          "conductor#94",
          "conductor#107",
          "conductor#117",
          "conductor#121",
          "conductor#122",
          "conductor#124",
          "conductor#126",
          "conductor#182",
          "conductor#195",
          "conductor#198",
          "conductor#199",
          "conductor#200",
          "conductor#201",
          "conductor#202",
          "conductor#203",
          "conductor#204",
          "conductor#205",
          "conductor#207",
          "conductor#209",
          "conductor#210",
          "conductor#211",
          "conductor#215",
          "conductor#226",
          "conductor#273",
          "conductor#307",
          "conductor#308",
          "conductor#309",
          "conductor#310",
          "conductor#311",
          "conductor#312",
          "conductor#315",
          "conductor#322",
          "conductor#325",
          "conductor#327",
          "conductor#328",
          "conductor#329",
          "conductor#336",
          "conductor#338",
          "conductor#339",
          "conductor#341",
          "conductor#342",
          "conductor#343",
          "conductor#349",
          "conductor#350",
          "conductor#351",
          "conductor#358",
          "conductor#359",
          "conductor#362",
          "conductor#363",
          "conductor#364",
          "conductor#368",
          "conductor#370",
          "conductor#372",
          "conductor#374",
          "conductor#375",
          "conductor#376",
          "conductor#377",
          "conductor#382",
          "conductor#383",
          "conductor#385",
          "conductor#386",
          "conductor#387",
          "conductor#388",
          "conductor#389",
          "conductor#390",
          "conductor#393",
          "conductor#396",
          "conductor#398",
          "conductor#402"
        ],
        edges: [
          ["conductor#307", "conductor#309"],
          ["conductor#308", "conductor#309"],
          ["conductor#307", "conductor#308"],
          ["conductor#222", "conductor#226"],
          ["conductor#218", "conductor#219"],
          ["conductor#217", "conductor#219"],
          ["conductor#195", "conductor#219"],
          ["conductor#193", "conductor#219"],
          ["conductor#227", "conductor#215"],
          ["conductor#219", "conductor#215"],
          ["conductor#218", "conductor#212"],
          ["conductor#219", "conductor#211"],
          ["conductor#219", "conductor#210"],
          ["conductor#219", "conductor#209"],
          ["conductor#219", "conductor#207"],
          ["conductor#219", "conductor#205"],
          ["conductor#219", "conductor#204"],
          ["conductor#248", "conductor#203"],
          ["conductor#219", "conductor#203"],
          ["conductor#94", "conductor#203"],
          ["conductor#219", "conductor#202"],
          ["conductor#219", "conductor#201"],
          ["conductor#219", "conductor#200"],
          ["conductor#219", "conductor#199"],
          ["conductor#219", "conductor#198"],
          ["conductor#194", "conductor#195"],
          ["conductor#54", "conductor#195"],
          ["conductor#248", "conductor#182"],
          ["conductor#83", "conductor#182"],
          ["conductor#226", "conductor#126"],
          ["conductor#222", "conductor#126"],
          ["conductor#212", "conductor#126"],
          ["conductor#193", "conductor#122"],
          ["conductor#49", "conductor#122"],
          ["conductor#117", "conductor#121"],
          ["conductor#219", "conductor#117"],
          ["conductor#72", "conductor#117"],
          ["conductor#212", "conductor#107"],
          ["conductor#97", "conductor#107"],
          ["conductor#57", "conductor#107"],
          ["conductor#97", "conductor#94"],
          ["conductor#53", "conductor#94"],
          ["conductor#219", "conductor#57"],
          ["conductor#212", "conductor#57"],
          ["conductor#72", "conductor#57"],
          ["conductor#66", "conductor#57"],
          ["conductor#53", "conductor#57"],
          ["conductor#219", "conductor#49"],
          ["conductor#77", "conductor#49"],
          ["conductor#57", "conductor#49"],
          ["conductor#53", "conductor#49"],
          ["conductor#248", "conductor#46"]
        ],
        cards: %{
          "conductor#402" => %{
            t:
              "No pull request waits on the GitHub publish job: it runs in its own push-to-master workflow, so Conductor never counts it as a required check",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#398" => %{
            t:
              "GitHub shows only master: CI pushes each new master to GitHub after the history scan passes, and no work-in-progress branch reaches GitHub",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#396" => %{
            t:
              "The Storybook shows a story for each component that a page uses, and a test fails when a page uses a component with no story",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#393" => %{
            t:
              "Conductor runs a Phoenix LiveView with the fix for CVE-2026-144442, so the Code Scan of every pull request passes again",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#390" => %{
            t:
              "Conductor deletes a Card's branch when it merges the pull request, and the 154 branches already merged are gone from Gitea and GitHub",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#389" => %{
            t:
              "The README speaks to the public: why Conductor exists, how it works and a three-step start, under an MIT license",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#388" => %{
            t:
              "The repo keeps Conductor's square avatar, drawn from the favicon, as an SVG source and a 1024 px PNG",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#387" => %{
            t:
              "The landing page fades in straight onto the 3D motion, and it loads a still picture only when the motion cannot run",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#386" => %{
            t:
              "The Owner grants a move into Build in plain words, such as \"put 383 and 385 in build\", and Conductor still grants only what the Owner wrote",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#385" => %{
            t:
              "The coverage step of CI passes on a pull request whose branch is behind master, as nothing in the test job changes the git state that the step reads",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#383" => %{
            t:
              "Every app page shows the side-panel icon at each width, and the side menu slides in and out smoothly at each width",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#382" => %{
            t:
              "A closed Card gets no new Stop, so it never sticks on the Progress page or sends a false Delay",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#377" => %{
            t:
              "The favicons show in the live app, as Conductor serves the digested icon files that each page links",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#376" => %{
            t:
              "CI scans the whole git history for secrets, so the repo is safe to mirror to GitHub",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#375" => %{
            t:
              "The repo builds the public site, the landing page and the Docs at /docs, as static files, and the landing page links to GitHub and the Docs",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#374" => %{
            t:
              "A new copy of Conductor starts with its own release settings, so a config change reaches the very next Deploy",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#372" => %{
            t:
              "The Docs open on the README page, as each README of the repo has its own page name, and a test follows the real Docs from their start page",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#370" => %{
            t:
              "Every page of Conductor shows the Conductor wing favicon of conductor.dendral.net, in a dark and a light version",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#368" => %{
            t:
              "CI compares changed-line coverage with the master that it read at the start of the run, so a merge on master during a run never turns it red",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#364" => %{
            t:
              "The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#363" => %{
            t:
              "make start opens a start page that links to the Progress page, the Controls page and the Docs, and no page links to a page that does not exist",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#362" => %{
            t:
              "The TechLead keeps one session through compaction and never restarts itself only because its context fills, so the Owner's chat is never archived",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#359" => %{
            t:
              "A Card in Build that waits its turn for an Engineer shows waiting for an Engineer, and Conductor sends no Delay for it",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#358" => %{
            t:
              "The Progress page shows each to-do item of no Card, such as a failed Deploy that the TechLead did not see, and never crashes on it",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#351" => %{
            t:
              "The unlink scenario test runs on the test clock alone, so it no longer fails a pull request at random",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#350" => %{
            t:
              "Conductor never sends an Engineer its own comment back, because each Engineer comment carries the from=engineer mark",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#349" => %{
            t:
              "A grant line that starts with the grant and has more words after it still grants, so the Owner's grant from the phone is never lost",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#343" => %{
            t:
              "The Owner reads each time in the Delay email and the to-do list in the Owner's time zone, such as Eastern, not UTC",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#342" => %{
            t:
              "The session-end wrapper test allows 10 seconds, so a busy CI machine no longer fails it while the wrapper works",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#341" => %{
            t:
              "An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#339" => %{
            t:
              "An Engineer no longer gets a red CI because master moved: Conductor's MasterCurrent Check updates the branch, and the PR current CI check is removed",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#338" => %{
            t:
              "The TechLead links and unlinks the Cards that a Card waits on with Conductor tools, so a stale dependency never blocks a Card",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#336" => %{
            t:
              "The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#329" => %{
            t:
              "The Owner reads the TechLead's to-do list at a glance: one numbered item per block, each on its own lines",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#328" => %{
            t:
              "make start gives Conductor every setting of .env.example, so the Delay emails reach the Owner",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#327" => %{
            t:
              "Conductor starts the Engineer of a Card whose repo name has capitals, such as Dendral-Platform",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#325" => %{
            t:
              "The Owner grants a move into Build in the TechLead chat, and the TechLead moves the Card with a Conductor tool, also from the phone",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#322" => %{
            t:
              "run_check_again on CodeReviewPassed runs the code review of the same commit again, so a wrong saved review no longer leaves a Card waiting for the Owner",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#315" => %{
            t:
              "The README says why Conductor exists, and AGENTS.md and the security guide start from it",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#312" => %{
            t:
              "A Deploy goes live again: each copy of Conductor runs with no Erlang distribution, so the standby no longer clashes with the working copy's node name",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#311" => %{
            t:
              "The TechLead sends Conductor's Commands and Queries as MCP tools that the AI Session Adapter gives it, so it can run Checks again, restart an Engineer and restart itself",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#310" => %{
            t:
              "The TechLead starts with the homework rule and the communication style guide, and the Stop scan refuses a proposal with no true Checked line",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#309" => %{
            t:
              "A Command that fails 3 times stops, and the Owner gets a Delay instead of hours of retries",
            s: "blocked",
            why: "Waits on #307, #308"
          },
          "conductor#308" => %{
            t:
              "A merge refused because master moved updates the branch at once, so two merges in the same second never leave a Card waiting for hours",
            s: "blocked",
            why: "Waits on #307"
          },
          "conductor#307" => %{
            t:
              "A merge job whose pull request is already merged ends as a success, so no job of a Done Card retries for days",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#302" => %{
            t:
              "The roadmap graph shows only the open Cards of the Feature parity milestone, with its count, so the graph is the burn-down",
            s: "working",
            time: "12m",
            since: "5m",
            eta: "10:14 AM",
            now: "Working: writing the tests and the code",
            d:
              "Card of the Feature parity milestone, from the Known breaks list of conductor#138.",
            pr: "PR",
            late: true
          },
          "conductor#273" => %{
            t:
              "The ClaudeCode Adapter reaches Engineers in the Engineer folder no more, once every Engineer runs as its Card's Linux user",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#227" => %{
            t:
              "The build fails on a new shell script in Conductor, so each new step is Elixir unless the Owner lists the script",
            s: "done"
          },
          "conductor#226" => %{
            t:
              "A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent",
            s: "blocked",
            why: "Waits on #222"
          },
          "conductor#225" => %{
            t:
              "The TechLead's tool policy sends a command that can run longer than 30 seconds to the background, so the Owner always gets an answer",
            s: "done"
          },
          "conductor#224" => %{
            t:
              "A red check on master gets one Card, and every Engineer in Build hears of it once, so no Engineer fixes master alone",
            s: "done"
          },
          "conductor#223" => %{
            t:
              "An Engineer's input box never holds a suggested prompt, so a stray Enter never sends a false TechLead message or a merge",
            s: "done"
          },
          "conductor#222" => %{
            t:
              "A refusal by the AI Coding Tool's own guard of a command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence",
            s: "working",
            time: "5h 00m",
            since: "1h 30m",
            eta: "6:35 PM",
            now: "Working: writing the tests and the code",
            d:
              "Card of the Feature parity milestone, from the Known breaks list of conductor#138.",
            pr: "PR"
          },
          "conductor#219" => %{
            t:
              "An agent reads each guide's Owner rule and current rule in the guide itself, and finds the current decision record in the decision log",
            s: "working",
            time: "5h 00m",
            since: "1h 30m",
            eta: "9:35 AM",
            now: "Working: 16 Cards wait on this one",
            d:
              "Card of the Feature parity milestone, from the Known breaks list of conductor#138.",
            pr: "PR"
          },
          "conductor#218" => %{
            t:
              "A new Command needs no Credo exception: one pattern exempts every module whose only job is to hold a list, and the limit stays 10",
            s: "done"
          },
          "conductor#217" => %{
            t:
              "An agent reads guides that name only built modules, describe the Clock as it runs, and use the Owner's goal and card names",
            s: "done"
          },
          "conductor#216" => %{
            t:
              "Conductor reads the Irreversible label only by its scoped name change/irreversible, so the org label and the repo label read as one",
            s: "done"
          },
          "conductor#215" => %{
            t:
              "Conductor starts by itself when the workstation boots, so no Card waits for a person to run make start",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#214" => %{
            t:
              "A newer master commit stops a Deploy that is still running, so Conductor goes live on the newest commit with no wasted build",
            s: "done"
          },
          "conductor#213" => %{
            t:
              "The TechLead gets one message when a Deploy of Conductor fails, with the commit and the failed step",
            s: "done"
          },
          "conductor#212" => %{
            t:
              "The Owner or the TechLead restarts one Card's Engineer, or swaps its model or its AI Coding Tool, while the other Engineers keep running",
            s: "ci",
            time: "5h 00m",
            since: "1h 30m",
            eta: "5:03 PM",
            now: "Waiting: CI on the pushed commit",
            d:
              "Card of the Feature parity milestone, from the Known breaks list of conductor#138.",
            pr: "PR"
          },
          "conductor#211" => %{
            t:
              "Conductor switches back to the old copy when the new copy crashes after it takes the lock (RollBack)",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#210" => %{
            t:
              "Once a week the TechLead gets the list of code that the code review scored lowest, so the Owner can pick what to refactor",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#209" => %{
            t:
              "The build fails on each break of a rule that the guides say a check keeps: term parity, Transition names, marker posts and the Clock's time",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#207" => %{
            t:
              "The Owner gets each Delay alert as a message outside Gitea, sent through the Activepieces Adapter",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#206" => %{
            t:
              "The Owner runs one report that lists each gap between the guides and the code, with every timer outside the Poller among them",
            s: "done"
          },
          "conductor#205" => %{
            t:
              "A slow or failing Sensor never holds up the other Sensors, and the Owner sees a Sensor that cannot read as unreachable",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#204" => %{
            t:
              "The Owner or the TechLead runs any Check of a Card again with one Command, and each TechLead session knows the Command",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#203" => %{
            t:
              "The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order",
            s: "blocked",
            why: "Waits on #248, #219, #94"
          },
          "conductor#202" => %{
            t:
              "The Owner sees the Building label only on a Card whose Engineer runs, because Conductor removes it whenever the Engineer stops",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#201" => %{
            t:
              "The Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test of its Scenarios passes",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#200" => %{
            t:
              "Conductor's guides point to the design review that the TechLead follows by hand in dendral/guides, and no longer describe one that Conductor runs",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#199" => %{
            t:
              "Conductor validates a Card's spec before its Engineer starts, so no Engineer builds from a Card with a missing section or a broken Story (SpecValid)",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#198" => %{
            t:
              "Conductor holds the merge of a Card while a shortcut tag that the Card fixes stays in the code (the NoShortcuts Check)",
            s: "blocked",
            why: "Waits on #219"
          },
          "conductor#197" => %{
            t:
              "Conductor updates a pull request that is behind master while its Card is in Build, so no Card stops when another Card merges",
            s: "done"
          },
          "conductor#196" => %{
            t:
              "Oban's jobs table has a stated bound and a remover, so it stays small after 1,000 Card runs",
            s: "done"
          },
          "conductor#195" => %{
            t:
              "An agent reads a ubiquitous language of about 50 terms, each the name of a thing that Conductor has built",
            s: "blocked",
            why: "Waits on #54"
          },
          "conductor#194" => %{
            t:
              "An agent reads one fix rule in Card Lifecycle: a fix runs once for each new input, and a Card that does not move is a Delay",
            s: "done"
          },
          "conductor#193" => %{
            t:
              "An agent reads ReviewToDone as the five Checks that are new in Review, with no copies of BuildToReview",
            s: "done"
          },
          "conductor#182" => %{
            t:
              "The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels",
            s: "blocked",
            why: "Waits on #248, #83"
          },
          "conductor#132" => %{
            t:
              "Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)",
            s: "working",
            time: "5h 00m",
            since: "1h 30m",
            eta: "10:21 AM",
            now: "Working: writing the tests and the code",
            d:
              "Card of the Feature parity milestone, from the Known breaks list of conductor#138.",
            pr: "PR"
          },
          "conductor#127" => %{
            t:
              "Every recorded cassette passes the secret filter, so no token or address reaches the repo",
            s: "working",
            time: "5h 00m",
            since: "1h 30m",
            eta: "10:07 AM",
            now: "Fixing: CI failed twice on the same test",
            d:
              "Card of the Feature parity milestone, from the Known breaks list of conductor#138.",
            pr: "PR",
            delayed: true
          },
          "conductor#126" => %{
            t:
              "The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper",
            s: "blocked",
            why: "Waits on #226, #222, #212"
          },
          "conductor#124" => %{
            t:
              "The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#122" => %{
            t:
              "Each Transition runs every Check of card-lifecycle.md, so a Card moves only when the design says it may",
            s: "blocked",
            why: "Waits on #49"
          },
          "conductor#121" => %{
            t:
              "Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)",
            s: "blocked",
            why: "Waits on #117"
          },
          "conductor#117" => %{
            t:
              "When an Engineer session ends, Conductor records its exit and its token counts, even after a crash",
            s: "blocked",
            why: "Waits on #219, #72"
          },
          "conductor#107" => %{
            t:
              "Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token",
            s: "blocked",
            why: "Waits on #212, #97, #57"
          },
          "conductor#94" => %{
            t:
              "The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history",
            s: "blocked",
            why: "Waits on #97, #53"
          },
          "conductor#81" => %{
            t:
              "Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task",
            s: "draft",
            why: "Ready: nothing in its way"
          },
          "conductor#57" => %{
            t:
              "The Engineer always works from the latest Card state, without a reminder or a prompt",
            s: "blocked",
            why: "Waits on #219, #212, #72 …"
          },
          "conductor#49" => %{
            t:
              "A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make",
            s: "blocked",
            why: "Waits on #219, #77, #57 …"
          },
          "conductor#46" => %{
            t:
              "The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page",
            s: "blocked",
            why: "Waits on #248"
          }
        }
      }
    end
  end
end

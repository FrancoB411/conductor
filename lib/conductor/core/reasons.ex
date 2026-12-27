defmodule Conductor.Core.Reasons do
  @moduledoc """
  The Reason of each Command that Conductor runs (conductor#59): one plain sentence that says why Conductor ran it, for
  the Action log of its Card. The sentence has at most 200 characters, no newline and no HTML comment, and ends with a
  period (`fit/1`).

  - `of/2` gives the Reason of a picked Command from the Event that picked it. The EventBus calls it for each Command
    that it hands to ObanUniqueJob. A Command that a person sends through the API has a Reason from the person's Role
    (`%{role: role}`), and the settings of an Account a Reason from the start or end that they follow
    (`%{event: event}`).
  - `again/1` gives the Reason of the fix of a Check that the Owner or the TechLead asked to run again.
  - `moved_back/2` gives the Reason of a move back: the Stage drops because a Check failed. It names the earlier Stage
    and the Check, and for a failed code review the blocking rows.

  It matches each Event by its fields, as `Conductor.Core.CommandPicker.notify/1` does, so it names no Event module and
  stays within the limit of its dependencies.
  """

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Facts

  @max 200

  # Each two next columns of the Board, from the one column list of the CommandPicker (conductor#587): the Reason of a
  # move between them names its one Transition.
  @board CommandPicker.columns(:draft, :review)
  @next Enum.zip(@board, tl(@board))

  @typedoc "A picked Command (`Conductor.Core.CommandPicker.command/0`)."
  @type command :: %{required(:command) => atom(), optional(atom()) => term()}

  @doc "The Reason of `command`, which `event` picked, or which a person or a grant asked for."
  @spec of(command(), map()) :: String.t()
  def of(command, event), do: command |> sentence(event) |> fit()

  @doc "The Reason of `command`, the fix of a Check that the Owner or the TechLead asked to run again (conductor#204)."
  @spec again(command()) :: String.t()
  def again(%{command: name}),
    do: "Ran #{name} again: the Owner or the TechLead asked to run its Check again."

  @doc """
  The Reason of a move back of a Card to the Stage of `walk`, which the Check `walk.check` stopped, with the Card's
  `facts`: "Moved back to <Stage>: <detail>."
  """
  @spec moved_back(%{required(:stage) => atom(), required(:check) => module()}, map()) ::
          String.t()
  def moved_back(%{stage: stage, check: check}, facts),
    do: fit("Moved back to #{stage(stage)}: #{failed(name(check), facts)}.")

  # The detail of the Check that stopped the walk.
  defp failed("ReviewNotFailed", %{code_review: %{blocking: [_ | _] = rows}}),
    do: "the code review failed on rows #{words(rows)}"

  defp failed("ReviewNotFailed", _facts), do: "the code review failed"

  defp failed("CIGreen", facts), do: "CI failed on commit #{head(facts)}"
  defp failed("PullRequestOpen", _facts), do: "the pull request is not open"
  defp failed("MasterCurrent", facts), do: "the branch at commit #{head(facts)} is behind master"

  # shortcut: [sc-8a1eca40] only four Checks give a detail, and each other Check gives "<Check> gave Fail"; each Card
  # that adds a Check adds its clause; the upgrade path is conductor#122
  defp failed(check, _facts), do: "#{check} gave Fail"

  defp sentence(%{command: :start_engineer}, %{role: role}),
    do: "Started the Engineer: the #{role(role)} asked through the API."

  # A start keyed by the session that it follows starts the Engineer again (conductor#654).
  defp sentence(%{command: :start_engineer} = command, %{running: running, limit: limit}) do
    start =
      if String.contains?(Map.get(command, :fingerprint, ""), ":start_engineer:"),
        do: "Started the Engineer again: its session ended while the work goes on",
        else: "Started the Engineer: the Card was the top Card in Build that waited"

    start <> ", and #{running} of the limit of #{limit} Engineers ran."
  end

  defp sentence(%{command: :restart_engineer}, %{cause: "logged-out"}),
    do:
      "Restarted the Engineer: its session lost the Claude login, so Conductor wrote the login again and " <>
        "restarted it once."

  defp sentence(%{command: :restart_engineer} = command, %{role: role}),
    do:
      "Restarted the Engineer: the #{role(role)} asked through the API (model #{command[:model] || "as before"}, " <>
        "tool #{command[:tool] || "as before"})."

  defp sentence(%{command: :link_blocker, blocker: blocker}, %{role: role}),
    do: "Made the Card wait on #{blocker}: the #{role(role)} asked through the API."

  defp sentence(%{command: :unlink_blocker, blocker: blocker}, %{role: role}),
    do: "Ended the wait of the Card on #{blocker}: the #{role(role)} asked through the API."

  defp sentence(%{command: :put_in_draft}, %{role: role}),
    do:
      "Put the Card in Draft: the #{role(role)} asked through the API, and the Card was on no column of the Board."

  defp sentence(%{command: :move_into_build}, %{role: :tech_lead, line: line})
       when is_binary(line),
       do: ~s(Moved into Build: the TechLead spent the Owner's grant "#{line}".)

  defp sentence(%{command: :move_into_build}, %{role: role}),
    do: "Moved into Build: the #{role(role)} asked through the API."

  defp sentence(%{command: :approve_merge}, %{role: :tech_lead, line: line}) when is_binary(line),
    do: ~s(Approved the merge: the TechLead spent the Owner's grant "#{line}".)

  defp sentence(%{command: :approve_merge}, %{role: role}),
    do: "Approved the merge: the #{role(role)} asked through the API."

  defp sentence(%{command: :start_tech_lead}, %{since: _since}),
    do: "Started the TechLead: no session of the TechLead ran."

  defp sentence(%{command: :tell_tech_lead, count: count}, _changed),
    do: "Typed the TechLead's to-do list of #{count} items into its session: the list changed."

  defp sentence(%{command: :restart_tech_lead} = command, %{role: role}),
    do:
      "Restarted the TechLead from the hand-off #{command[:handoff] || "newest of its folder"}: the #{role(role)} " <>
        "asked through the API."

  defp sentence(%{command: :write_settings, card: account}, %{event: event}),
    do: "Wrote the tool settings of #{account}: #{settings_event(event)}."

  # The reason of each merge tells whether CI ran on the branch with the newest master (conductor#777).
  defp sentence(%{command: :merge_pull_request, head: head}, %{behind: master})
       when is_binary(master),
       do:
         "Merged the pull request at #{head} with no second CI run: it shares no code file with the new part of " <>
           "master, up to #{master}."

  defp sentence(%{command: :merge_pull_request, head: head}, _changed),
    do: "Merged the pull request at #{head}: its CI run passed with the newest master."

  defp sentence(%{command: :move_card, column: "Done"}, %{column: column}),
    do: "Moved from #{column} to Done: the pull request is merged."

  defp sentence(%{command: :move_card, column: to}, %{column: from, head: head}),
    do: "Moved from #{from} to #{to}: #{checks_passed(from, to)}#{on_commit(head)}."

  defp sentence(%{command: :tell_engineer, commit: commit}, _changed),
    do: "Told the Engineer: CI failed on commit #{commit}."

  defp sentence(%{command: :fresh_start, review: commit}, _changed),
    do: "Gave the Engineer a Fresh Start: the code review failed on commit #{commit}."

  defp sentence(%{command: :fresh_start}, %{failed_commits: failed}),
    do:
      "Gave the Engineer a Fresh Start: CI failed on #{length(failed)} commits, the newest #{List.last(failed)}."

  defp sentence(%{command: :review_code, head: head}, _changed),
    do: "Ran the code review of commit #{head}: no review of that commit exists."

  defp sentence(%{command: :find_shortcuts, head: head}, _changed),
    do: "Searched commit #{head} for the shortcut tags that the Card fixes."

  defp sentence(%{command: :update_branch, head: head, master: master}, _changed)
       when is_binary(master),
       do:
         "Updated the branch at commit #{head} from master #{master}: the branch is behind master."

  defp sentence(%{command: :update_branch, head: head}, _changed),
    do: "Updated the branch at commit #{head} from master: the branch is behind master."

  defp sentence(%{command: :notify_engineer, input: "epic_test"}, _changed),
    do: "Told the Engineer to update the Epic test: it does not match the Feature of the Epic."

  defp sentence(%{command: :notify_engineer, input: input}, %{detail: detail}),
    do: "Told the Engineer of a new #{input}: #{first_line(detail)}."

  defp sentence(%{command: :report_change}, %{reason: reason}), do: reason

  defp sentence(%{command: :report_change}, %{key: "approved:" <> move}),
    do: "Wrote the Owner's approval of move #{move} into Build on the Card."

  defp sentence(%{command: :report_change}, %{key: key}),
    do: "Told the Owner of a change to an input that the Owner approved: #{key}."

  defp sentence(%{command: :post_checks, head: head, checks: checks}, _ran),
    do: "Posted #{length(checks)} Check results on commit #{head}."

  defp sentence(%{command: :redraw_roadmap}, _changed),
    do: "Redrew the roadmap: the dependencies of the open Cards changed."

  defp sentence(%{command: :report_delay}, %{change: :not_acknowledged}),
    do: "Alerted the Owner: the TechLead did not read its to-do list in time."

  defp sentence(%{command: :report_delay}, %{comment: comment}),
    do: "Alerted the Owner of a Delay: #{first_sentence(comment)}."

  defp sentence(%{command: :stop_engineer}, %{why: why, found?: true}),
    do:
      "Stopped the Engineer and deleted the Card's Linux user: Conductor found it running after its work ended, as #{route(why)}."

  defp sentence(%{command: :stop_engineer}, %{why: why}),
    do: "Stopped the Engineer, if it ran, and deleted the Card's Linux user: #{route(why)}."

  defp sentence(%{command: :stop_engineer}, %{ended: _ended}),
    do: "Removed the Building label: the Engineer session ended while the work goes on."

  defp sentence(%{command: :close_epic, epic: epic, head: head}, _met),
    do: "Closed Epic #{epic}: the merge at #{head} passed the Epic test."

  # A Command that no clause above names with this Event: the Reasons test gives each Command name one Event, so a new
  # Command fails that test until it has its sentence.
  defp sentence(%{command: name}, _event), do: "Ran #{name}: Conductor has no Reason for it yet."

  # Each Check of the Transition between two next columns, or of each Transition between two columns further apart.
  defp checks_passed(from, to) do
    if next?(from, to),
      do: "each Check of #{from}To#{to} passed",
      else: "each Check from #{from} to #{to} passed"
  end

  defp next?(from, to), do: {from, to} in @next

  defp on_commit(nil), do: ""
  defp on_commit(head), do: " on commit #{head}"

  defp settings_event("grant-" <> rest) do
    case String.split(rest, "-") do
      [id, "start"] -> "grant #{id} started"
      [id, "end"] -> "grant #{id} ended"
      _other -> "grant #{rest} changed"
    end
  end

  defp settings_event("session-start-" <> _at), do: "a session of the Account started"
  defp settings_event("start-" <> _at), do: "Conductor started"
  defp settings_event(event), do: event

  # The route by which a Card's work ended (`Conductor.Core.Work.over/2`, conductor#464).
  defp route(:done), do: "the Card is Done"
  defp route(:off_board), do: "the Owner took the Card off the Board"
  defp route(:closed), do: "the Card's issue is closed"
  defp route(:not_open), do: "the Card is not open in the StateKeeper"

  defp role(:owner), do: "Owner"
  defp role(:tech_lead), do: "TechLead"
  defp role(role), do: to_string(role)

  defp stage(stage), do: stage |> Atom.to_string() |> String.capitalize()

  # The last part of the name of a Check module, such as "CIGreen".
  defp name(check), do: check |> Module.split() |> List.last()

  defp head(facts), do: Facts.head(facts) || "none"

  # "A", "A and B", "A, B and C".
  defp words([one]), do: one
  defp words(rows), do: Enum.join(Enum.drop(rows, -1), ", ") <> " and " <> List.last(rows)

  # The first line of `text` that holds words: an HTML comment, such as the marker `<!-- from=conductor -->` that
  # starts each comment of Conductor, and a blank line hold none (conductor#454).
  defp first_line(text) do
    text
    |> no_html_comments()
    |> String.split("\n")
    |> Enum.find("", &(String.trim(&1) != ""))
    |> String.trim()
    |> String.trim_trailing(".")
  end

  defp first_sentence(text),
    do: text |> first_line() |> String.split(". ", parts: 2) |> hd() |> String.trim_trailing(".")

  # One line of at most @max characters, with no HTML comment, which ends with a period.
  defp fit(sentence) do
    line =
      sentence
      |> no_html_comments()
      |> String.replace(~r/\s*\n\s*/, " ")
      |> String.trim()
      |> with_period()

    if String.length(line) > @max,
      do: String.slice(line, 0, @max - 4) <> "...",
      else: line
  end

  defp with_period(line), do: if(String.ends_with?(line, "."), do: line, else: line <> ".")

  # `text` without its HTML comments. A comment with no end runs to the end of `text`. It removes again until no
  # `<!--` is left, since a removal can join two halves of a new `<!--`.
  defp no_html_comments(text) do
    case Regex.replace(~r/<!--.*?(-->|\z)/s, text, "") do
      ^text -> text
      fewer -> no_html_comments(fewer)
    end
  end
end

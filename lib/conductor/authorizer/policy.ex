defmodule Conductor.Authorizer.Policy do
  @moduledoc """
  The one policy of Conductor: which Role may do which action (LetMe; guides/architecture/security-and-policy.md,
  section 2). LetMe denies each action that no `allow` of its rule allows. Only `Conductor.Authorizer` calls it.

  The Owner may do every action. The system Scope, with which the CommandPicker's Commands run, may do the actions
  of those Commands. A rule `own_card: true` allows an Engineer only on the Card of its own Scope. A rule
  `granted_card: true` allows the TechLead only on a Card that a live grant of the Owner names (conductor#325), and a
  rule `granted_setting: true` only a save of the one Setting and value that a live grant names (conductor#336).

  The action `:run_command` is the tool policy (guides/architecture/tool-policy.md): it allows the TechLead and an
  Engineer each command that no deny rule refuses. Each `deny refused_by: <rule>` names one deny rule of
  `Conductor.Authorizer.ToolPolicy`, which holds what the rule matches and its `use` line. A deny rule that also names
  `role: <role>` refuses the command for that Role only.
  """

  use LetMe.Policy, check_module: Conductor.Authorizer.Policy.Checks

  object :conductor do
    # The merge of a Card's pull request: the fix Command of the Check PullRequestMerged.
    action :merge_pull_request do
      allow role: :owner
      allow role: :system
    end

    # The update of a branch behind master from master: the fix Command of the Check MasterCurrent (conductor#49).
    action :update_branch do
      allow role: :owner
      allow role: :system
    end

    # The code review of a Card's pull request: the fix Command of the Check CodeReviewPassed (conductor#165).
    action :review_code do
      allow role: :owner
      allow role: :system
    end

    # The search for the shortcut tags that a Card fixes: the fix Command of the Check NoShortcuts (conductor#198).
    action :find_shortcuts do
      allow role: :owner
      allow role: :system
    end

    # The close of an Epic when the merge of a Card of the Epic meets it (conductor#201).
    action :close_epic do
      allow role: :owner
      allow role: :system
    end

    # The start of a Card's Engineer: the fix Command of the Check PullRequestOpen.
    action :start_engineer do
      allow role: :owner
      allow role: :system
    end

    # The end of a Card's Engineer: its Card got to Done, or the Owner took it off the Board (conductor#58).
    action :stop_engineer do
      allow role: :owner
      allow role: :system
    end

    # The Fresh Start of a Card's Engineer: CI failed on a second commit of the Card's pull request.
    action :fresh_start do
      allow role: :owner
      allow role: :system
    end

    # The restart of one Card's Engineer, which may swap its model or its tool (conductor#212): the Owner and the
    # TechLead send it through the API, and ObanUniqueJob runs it with the system Scope.
    action :restart_engineer do
      allow role: :owner
      allow role: :tech_lead
      allow role: :system
    end

    # The start of the TechLead when no session of it runs (conductor#291).
    action :start_tech_lead do
      allow role: :owner
      allow role: :system
    end

    # The add of a Card that is on no Board column to Draft (conductor#311): the TechLead files a Card, and Conductor
    # adds it with its own Git host token, so the Owner sees it.
    action :put_in_draft do
      allow role: :owner
      allow role: :tech_lead
      allow role: :system
    end

    # The write and the removal of a dependency of a Card on another Card (conductor#338): the TechLead unlinks a stale
    # dependency, and Conductor writes it with its own Git host token. An Engineer may not.
    action :link_blocker do
      allow role: :owner
      allow role: :tech_lead
      allow role: :system
    end

    action :unlink_blocker do
      allow role: :owner
      allow role: :tech_lead
      allow role: :system
    end

    # The typing of the TechLead's to-do list into its session, when the list changed (conductor#275).
    action :tell_tech_lead do
      allow role: :owner
      allow role: :system
    end

    # The restart of the TechLead from its hand-off (conductor#291): the TechLead and the Owner send it through the
    # API, and ObanUniqueJob runs it with the system Scope.
    action :restart_tech_lead do
      allow role: :owner
      allow role: :tech_lead
      allow role: :system
    end

    # The prompt to a Card's Engineer that CI ended red: the fix Command of the Check CIGreen.
    action :tell_engineer do
      allow role: :owner
      allow role: :system
    end

    # The notice to a Card's Engineer of a new Input: a change of the Card text, or a new Comment (conductor#57).
    action :notify_engineer do
      allow role: :owner
      allow role: :system
    end

    # The save of runtime Settings, such as the Engineer limit (conductor#203): the Owner saves any of them. The
    # TechLead saves one Setting only while a live grant of its Account names that Setting and that value: the Owner's
    # line "set <setting> to <value>" (conductor#336). The object is `%{changes: changes, granted: pairs}`, with the
    # Setting and the value of each of those grants. An Engineer may not.
    action :set_setting do
      allow role: :owner
      allow role: :tech_lead, granted_setting: true
    end

    # The Query "who am I" of the API: every proven Role may ask it (conductor#97).
    action :who_am_i do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer
    end

    # The Query of one Card through the API: an Engineer reads only its own Card (conductor#97).
    action :read_card do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer, own_card: true
    end

    # The Query of why CI failed on a Card's pull request, the failed lines of each failed job's log: an Engineer reads
    # only its own Card (conductor#341).
    action :read_ci_log do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer, own_card: true
    end

    # The Query of the TechLead token: only the Owner reads it, and hands it to the TechLead (conductor#97).
    action :read_tech_lead_token do
      allow role: :owner
    end

    # The move of a Card into the Board column of its Stage.
    action :move_card do
      allow role: :owner
      allow role: :system
    end

    # The move of a Card into Build that the Owner granted with the line "move <repo>#<n> into Build" (conductor#325):
    # the TechLead may move a Card only while a live grant of its Account names that Card. The object is
    # `%{card: card, granted: cards}`, with the Cards of those grants. Only the Owner grants (the action `:grant`).
    action :move_into_build do
      allow role: :owner
      allow role: :tech_lead, granted_card: true
      allow role: :system
    end

    # The approval of the merge of an Irreversible Card that the Owner granted with the line "merge <repo>#<n>"
    # (conductor#652): the TechLead may approve only while a live grant of its Account names that Card, as for
    # `:move_into_build`. The object is `%{card: card, granted: cards}`.
    action :approve_merge do
      allow role: :owner
      allow role: :tech_lead, granted_card: true
      allow role: :system
    end

    # The comment that names a change of an input the Owner approved with the move into Build.
    action :report_change do
      allow role: :owner
      allow role: :system
    end

    # The post of each Check's result on a Card's pull request, as one commit status (conductor#54).
    action :post_checks do
      allow role: :owner
      allow role: :system
    end

    # The message that alerts the Owner of a Delay (conductor#83, conductor#207, conductor#182).
    action :report_delay do
      allow role: :owner
      allow role: :system
    end

    # The Query of the to-do list of the caller's Role (conductor#83).
    action :read_to_do do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the TechLead's weekly refactor list: the lowest code review Scores of the week (conductor#210).
    action :read_refactor_list do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the Punch list of the Stops: each Cause with its total time (conductor#94).
    action :read_punch_list do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the counts of the refusals by rule (conductor#761).
    action :read_refusals do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the Performance measures of a day or a week (conductor#94).
    action :read_measures do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the lane of each active Engineer, for the Progress page (conductor#182).
    action :read_lanes do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the Controls page: the Settings of the Engineer limit and the Build queue (conductor#535).
    action :read_controls do
      allow role: :owner
      allow role: :tech_lead
    end

    # The Query of the roadmap graph, for the Progress page (conductor#182).
    action :read_roadmap do
      allow role: :owner
      allow role: :tech_lead
    end

    # The query of the Action log of one Card: each Command that Conductor ran on it, with its Reason (conductor#59).
    action :read_action_log do
      allow role: :owner
      allow role: :tech_lead
    end

    # The request to run one Check of a Card again, which drops its saved result (conductor#204): the Owner and the
    # TechLead only.
    action :run_check_again do
      allow role: :owner
      allow role: :tech_lead
    end

    # The start of a session of the TechLead or an Engineer: the TechLead's gets the Checks it can run again
    # (conductor#204), and each session gets its settings with the rules that the live grants of its Account lift
    # (conductor#126).
    action :start_session do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer
    end

    # The start of a subagent of the TechLead's or an Engineer's session, which gets the communication style guide
    # (conductor#81). Each Role starts only its own: the token names the session. The Owner may do every action.
    action :start_subagent do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer
    end

    # The redraw of the roadmap graph file from the dependencies of the open Cards (conductor#73).
    action :redraw_roadmap do
      allow role: :owner
      allow role: :system
    end

    # Each tool call of the TechLead's or an Engineer's session: the tool policy (conductor#72). The object is the call
    # and the rules that a live grant lifts for it.
    action :run_command do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer
      deny refused_by: :push_master
      deny refused_by: :remove_irreversible
      deny refused_by: :forge_owner_line
      deny refused_by: :type_into_tech_lead
      deny refused_by: :edit_policy_files

      # No session opens a secret file or changes production (conductor#126): the TechLead keeps AGENTS.md rules 2 and
      # 6 too (conductor#311). An Engineer's file rules follow git and its Card (conductor#126); the TechLead runs in
      # no clone, so those two rules refuse only an Engineer.
      deny refused_by: :secret_file

      # shortcut: [sc-5e2b9d14] the TechLead reads the state of the Engineers and of the Deploy with ps, tmux and the
      # logs ~/conductor/*.log, and no rule refuses those reads, against guides/architecture/boundary.md rule 10; the
      # upgrade path is the TechLead's own Linux user and the Queries engineers and deploy_status, conductor#271
      deny refused_by: :file_outside_git, role: :engineer
      deny refused_by: :locked_file, role: :engineer
      deny refused_by: :production_command
      # Only the TechLead: the Owner waits on its chat. An Engineer's waits are conductor#121.
      deny refused_by: :long_command_in_foreground, role: :tech_lead

      # Only the TechLead: the Owner's click in its session grants (conductor#507). An Engineer's click grants nothing.
      deny refused_by: :answer_own_question, role: :tech_lead

      # Only an Engineer: it asks the TechLead with a Card comment, never with a dialog (conductor#650). The TechLead
      # still asks the Owner with the question tool, as the Owner's click grants (conductor#507).
      deny refused_by: :ask_with_comment, role: :engineer
    end

    # The end of an Engineer session, which the wrapper of the session sends (conductor#117): the Engineer of the Card,
    # as the end comes from its own session, and the Owner, who may do every action. The TechLead may not.
    action :end_session do
      allow role: :owner
      allow role: :engineer, own_card: true
    end

    # A refusal of the AI Coding Tool's own guard, which the PermissionDenied hook of an Engineer session sends
    # (conductor#222): the Engineer of the Card, as the refusal comes from its own session, and the Owner, who may do
    # every action. The TechLead may not.
    action :report_refusal do
      allow role: :owner
      allow role: :engineer, own_card: true
    end

    # The scan of a reply or a tool output of a session, which the Stop and the PostToolUse hook of the session send
    # (conductor#226): the TechLead and an Engineer, each for its own session.
    action :scan_output do
      allow role: :owner
      allow role: :tech_lead
      allow role: :engineer
    end

    # The Owner's grant, which lifts one deny rule of :run_command for one Account (conductor#72).
    action :grant do
      allow role: :owner
    end

    # The line of the Owner's chat with the TechLead, which the TechLead's UserPromptSubmit hook sends (conductor#72).
    action :relay_owner_line do
      allow role: :owner
      allow role: :tech_lead
    end

    # The settings of a session's AI coding tool, rewritten when a grant starts or ends (conductor#72).
    action :write_settings do
      allow role: :owner
      allow role: :system
    end
  end
end

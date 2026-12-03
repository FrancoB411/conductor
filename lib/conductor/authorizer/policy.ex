defmodule Conductor.Authorizer.Policy do
  @moduledoc """
  The one policy of Conductor: which Role may do which action (LetMe; guides/architecture/security-and-policy.md,
  section 2). LetMe denies each action that no `allow` of its rule allows. Only `Conductor.Authorizer` calls it.

  The Owner may do every action. The system Scope, with which the CommandPicker's Commands run, may do the actions
  of those Commands. A rule `own_card: true` allows an Engineer only on the Card of its own Scope.
  """

  use LetMe.Policy, check_module: Conductor.Authorizer.Policy.Checks

  object :conductor do
    # The merge of a Card's pull request: the fix Command of the CheckStep PullRequestMerged.
    action :merge_pull_request do
      allow role: :owner
      allow role: :system
    end

    # The start of a Card's Engineer: the fix Command of the CheckStep PullRequestOpen.
    action :start_engineer do
      allow role: :owner
      allow role: :system
    end

    # The Fresh Start of a Card's Engineer: CI failed on a second commit of the Card's pull request.
    action :fresh_start do
      allow role: :owner
      allow role: :system
    end

    # The prompt to a Card's Engineer that CI ended red: the fix Command of the CheckStep CIGreen.
    action :tell_engineer do
      allow role: :owner
      allow role: :system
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

    # The Query of the TechLead token: only the Owner reads it, and hands it to the TechLead (conductor#97).
    action :read_tech_lead_token do
      allow role: :owner
    end

    # The move of a Card into the Board column of its Stage.
    action :move_card do
      allow role: :owner
      allow role: :system
    end

    # The comment that names a change of an input the Owner approved with the move into Build.
    action :report_change do
      allow role: :owner
      allow role: :system
    end
  end
end

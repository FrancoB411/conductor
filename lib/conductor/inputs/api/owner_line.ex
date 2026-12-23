defmodule Conductor.Inputs.API.OwnerLine do
  @moduledoc """
  The Owner's line in the TechLead's session, which `Conductor.Inputs.API.HookRoute` hands to
  `Conductor.Inputs.API.Grants` (guides/architecture/tool-policy.md, section 4). It comes on two paths, and `via`
  names it:

  - `tech lead chat`: the line that the Owner types, which the TechLead's UserPromptSubmit hook sends (conductor#72).
    The hook sends each prompt of the chat, so only a line that the one sender rule `Conductor.Core.EngineerState.from/2`
    names as the Owner's reaches `Grants` (conductor#524): the to-do list that Conductor types, a prompt of the TechLead
    and the wake-up at the end of a background job never do.
  - `tech lead click`: each option that the Owner clicks in the TechLead's question, which the TechLead's PostToolUse
    hook sends (conductor#507). The Owner reads the label before the click, so a label that names a grant, such as
    "start conductor#506", grants as the typed line does; any other label records nothing.

  The question tool is Claude Code's `AskUserQuestion`. Its output holds `questions` and `answers`, which maps each
  question's text to its answer. An answer counts only when it is one offered option of its question: an answer that
  the Owner typed in place of an option, several options of a multiSelect, and a skipped question count not. A dialog
  that ended by itself while the Owner was away (`afkTimeoutMs`) counts not at all. A subagent's question and an
  Engineer's question grant nothing. The model cannot write the answers: the deny rule `answer_own_question` refuses a
  call of the TechLead whose input holds them.

  Only this module, which reads the answer, and the deny rule `answer_own_question` know the question tool; `Grants`
  and the grant line reader read a line, as for any AI Coding Tool.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.API.Grants
  alias Conductor.Inputs.Sensors.EngineerState
  alias Conductor.Scope

  @doc """
  Records the grant or the withdraw of the line `line` of the TechLead's chat when the Owner typed it; or why not.
  `{:not_owner, sender}` names the sender of a line that the Owner did not type: such a line never reaches `Grants`.
  """
  @spec typed(String.t()) :: Grants.result() | {:not_owner, String.t()}
  def typed(line) do
    case EngineerState.from("UserPromptSubmit", %{"prompt" => line}) do
      "owner" -> Grants.record(owner(), line, "tech lead chat")
      sender -> {:not_owner, sender}
    end
  end

  @doc "Records the grant of each option that the Owner clicked, from the PostToolUse hook input `params` of `scope`."
  @spec clicked(Scope.t(), map()) :: :ok
  def clicked(%Scope{} = scope, params) do
    if scope.role == :tech_lead and Authorizer.authorize(scope, :relay_owner_line) == :ok do
      Enum.each(clicks(params), &Grants.record(owner(), &1, "tech lead click"))
    end

    :ok
  end

  # The Owner's Scope: the TechLead's session relays the line, and the grant is the Owner's.
  defp owner do
    owner = Application.fetch_env!(:conductor, Conductor.Inputs.API.Authenticator)[:owner]
    Scope.for_account(owner, :owner)
  end

  defp clicks(%{"agent_id" => agent}) when is_binary(agent), do: []

  defp clicks(%{
         "tool_name" => "AskUserQuestion",
         "tool_response" => %{"answers" => %{} = answers, "questions" => questions} = output
       })
       when is_list(questions) and not is_map_key(output, "afkTimeoutMs") do
    skipped = unanswered(output)

    for %{"question" => question, "options" => options} when is_list(options) <- questions,
        question not in skipped,
        label = answers[question],
        is_binary(label),
        Enum.any?(options, &match?(%{"label" => ^label}, &1)),
        do: label
  end

  defp clicks(_params), do: []

  defp unanswered(%{"annotations" => %{} = annotations}),
    do: for({question, %{"unanswered" => why}} when is_binary(why) <- annotations, do: question)

  defp unanswered(_output), do: []
end

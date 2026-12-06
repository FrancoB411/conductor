defmodule Conductor.Commands.ReviewCode do
  @moduledoc """
  Runs Conductor's code review of a Card's pull request at one commit, and writes the result as one comment on the Card
  (conductor#165; guides/architecture/validation-and-review.md, section 5). It is the fix Command of the Check
  `CodeReviewPassed`. The CommandPicker picks it once for each commit, and ObanUniqueJob drops a repeat.

  It reads the Card's comments first, and runs no review when one of that commit exists already: a saved result is
  never sampled again. It runs none either when the pull request has a newer commit; the review of that commit comes
  with its own Event. Otherwise it reads the Card spec, the diff and the section of each guide rule of the checklist
  at master, leaves the recorded test answers out of the diff (`CodeReview.reviewable_diff/1`; the citation check and
  the fingerprint read the same diff), calls the Reviewer once, reads the Guides at the commit when a `KEEPS` row quotes a Rule (conductor#287), and judges the answer with `Conductor.Core.CodeReview`: the closed checklist, the
  citation check, the shrinking blocking set and the budget. The comment ends with the marker that the GitHost Sensor
  reads back as the Card's `CodeReview` Fact.

  It asks the Authorizer first; only the system Scope and the Owner may run the code review.
  """

  use Conductor.Command, name: :review_code, params: [card: "card", head: "head"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.Reviewer
  alias Conductor.Authorizer
  alias Conductor.Core.CodeReview
  alias Conductor.Core.CodeReview.Checklist
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Scope

  @doc "Reviews the pull request of `card` at `head` once, and writes the review on the Card, when `scope` may."
  @spec run(Scope.t(), %{card: String.t(), head: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head}) do
    with :ok <- Authorizer.authorize(scope, :review_code, card),
         {:ok, comments} <- GitHost.comments(card),
         history = Comment.reviews(card, comments),
         false <- Enum.any?(history, &(&1.commit == head)),
         {:ok, %{number: number, head: ^head}} <- GitHost.pull_request(card) do
      review(card, head, number, history)
    else
      # A review of this commit exists, or the pull request moved on: nothing to review.
      true -> :ok
      {:ok, _newer_or_none} -> :ok
      error -> error
    end
  end

  defp review(card, head, number, history) do
    with {:ok, %{body: spec}} <- GitHost.card(card),
         {:ok, diff} <- GitHost.diff(card, number),
         diff = CodeReview.reviewable_diff(diff),
         {:ok, guides} <- guides(card),
         items = checklist(spec, guides),
         inputs = %{commit: head, spec: spec, checklist: Checklist.text(items), diff: diff},
         {:ok, answer} <- Reviewer.review(card, inputs),
         {:ok, rule_guides} <- rule_guides(card, head, items) do
      result = CodeReview.judge(answer.text, items, diff, history, rule_guides)
      GitHost.add_comment(card, Comment.text(result, head, fingerprint(inputs, guides, answer)))
    end
  end

  defp checklist(spec, guides),
    do: Checklist.items(spec, for({key, text, _commit} <- guides, into: %{}, do: {key, text}))

  defp fingerprint(inputs, guides, answer),
    do:
      CodeReview.inputs(
        commit: inputs.commit,
        spec: inputs.spec,
        guides: for({key, _text, commit} <- guides, do: [key, commit]),
        prompt: answer.prompt,
        model: answer.model
      )

  # The Guides of the Card's repo at `head`, each `{path, text}`, for the code check of the Rules that the `KEEPS`
  # rows quote (conductor#287): the Guides as the pull request leaves them, so master and the diff in one read. A
  # checklist whose `KEEPS` rows quote no Rule needs no Guide, and reads none.
  defp rule_guides(card, head, items) do
    [repo, _number] = String.split(card, "#", parts: 2)

    if CodeReview.reads_guides?(items) do
      with {:ok, files} <- GitHost.archive(repo, head), do: {:ok, CodeReview.guides(files)}
    else
      {:ok, []}
    end
  end

  # The section of each guide rule of the checklist, with the commit that last changed its file, as
  # `{key, text, commit}`: nil text when the guide has no such section. A rule of the Card's repo reads that repo.
  defp guides(card) do
    [repo, _number] = String.split(card, "#", parts: 2)

    Enum.reduce_while(Checklist.rules(), {:ok, []}, fn rule, {:ok, found} ->
      case guide(rule, repo) do
        {:ok, guide} -> {:cont, {:ok, found ++ [guide]}}
        error -> {:halt, error}
      end
    end)
  end

  defp guide(rule, card_repo) do
    with {:ok, file} <-
           GitHost.file(
             if(rule.repo == :card, do: card_repo, else: rule.repo),
             "master",
             rule.path
           ),
         do: {:ok, {Checklist.key(rule), Checklist.section(file.text, rule.anchor), file.commit}}
  end
end

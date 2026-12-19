defmodule Conductor.Commands.ReviewCode do
  @moduledoc """
  Runs Conductor's code review of a Card's pull request at one commit, and writes the result as one comment on the Card
  (conductor#165; guides/architecture/validation-and-review.md, section 5). It is the fix Command of the Check
  `CodeReviewPassed`. The CommandPicker picks it once for each commit, and ObanUniqueJob drops a repeat.

  It reads the Card's comments first, and runs no review when one of that commit exists already: without a request, a
  saved result is never sampled again. A request to run `CodeReviewPassed` again names its time in the job (`again`,
  conductor#322), as for TellEngineer; with it, ReviewCode reviews the commit once more, the judge reads the history
  as it is, and the marker names that time, so the review answers the request (conductor#473). It runs none either when the pull request has a newer commit; the review of that commit comes
  with its own Event. Otherwise it reads the Card spec, the diff and the guides of dendral/guides and of the Card's repo
  at master (each section with a `(checked by review: ...)` line is a RULE row, conductor#300), leaves the recorded test answers out of the diff (`CodeReview.reviewable_diff/1`; the citation check and
  the fingerprint read the same diff), calls the Reviewer once, reads the Guides at the commit when an `ENFORCED` row quotes a Rule (conductor#287), and judges the answer with `Conductor.Core.CodeReview`: the closed checklist, the
  citation check, the shrinking blocking set and the budget. The comment ends with the marker that the GitHost Sensor
  reads back as the Card's `CodeReview` Fact.

  It asks the Authorizer first; only the system Scope and the Owner may run the code review.
  """

  use Conductor.Command,
    name: :review_code,
    moves_card: true,
    params: [card: "card", head: "head"],
    optional: [again: "again"],
    input: [:head]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.Reviewer
  alias Conductor.Authorizer
  alias Conductor.Core.CodeReview
  alias Conductor.Core.CodeReview.Checklist
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Scope

  # The repo of the universal guides, dendral/guides.
  @guides_repo "guides"

  @doc """
  Reviews the pull request of `card` at `head` once, and writes the review on the Card, when `scope` may. With
  `again`, it reviews `head` even when a review of it exists.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:head) => String.t(),
          optional(:again) => String.t()
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head} = params) do
    with :ok <- Authorizer.authorize(scope, :review_code, card),
         {:ok, comments} <- GitHost.comments(card),
         history = Comment.reviews(card, comments),
         false <- reviewed?(history, params),
         {:ok, %{number: number, head: ^head}} <- GitHost.pull_request(card) do
      review(card, head, number, history, params[:again])
    else
      # A review of this commit exists and no request asks for another, or the pull request moved on: nothing to review.
      true -> :ok
      {:ok, _newer_or_none} -> :ok
      error -> error
    end
  end

  # Whether a review of the commit exists and no request asks to review it again (conductor#322).
  defp reviewed?(_history, %{again: _at}), do: false
  defp reviewed?(history, %{head: head}), do: Enum.any?(history, &(&1.commit == head))

  defp review(card, head, number, history, again) do
    with {:ok, %{body: spec}} <- GitHost.card(card),
         {:ok, diff} <- GitHost.diff(card, number),
         diff = CodeReview.reviewable_diff(diff),
         {:ok, rules} <- rules(card),
         items = Checklist.items(spec, rules),
         inputs = %{commit: head, spec: spec, checklist: Checklist.text(items), diff: diff},
         {:ok, answer} <- Reviewer.review(card, inputs),
         {:ok, rule_guides} <- rule_guides(card, head, items) do
      result = CodeReview.judge(answer.text, items, diff, history, rule_guides)

      GitHost.add_comment(
        card,
        Comment.text(result, head, fingerprint(inputs, rules, answer), again)
      )
    end
  end

  defp fingerprint(inputs, rules, answer),
    do:
      CodeReview.inputs(
        commit: inputs.commit,
        spec: inputs.spec,
        guides: for(rule <- rules, do: [rule.key, rule.text]),
        prompt: answer.prompt,
        model: answer.model
      )

  # The Guides of the Card's repo at `head`, each `{path, text}`, for the code check of the Rules that the `ENFORCED`
  # rows quote (conductor#287): the Guides as the pull request leaves them, so master and the diff in one read. A
  # checklist whose `ENFORCED` rows quote no Rule needs no Guide, and reads none.
  defp rule_guides(card, head, items) do
    [repo, _number] = String.split(card, "#", parts: 2)

    if CodeReview.reads_guides?(items) do
      with {:ok, files} <- GitHost.archive(repo, head), do: {:ok, CodeReview.guides(files)}
    else
      {:ok, []}
    end
  end

  # The RULE rows of the checklist (conductor#300): the sections with a checked by review line of each guide at master,
  # of dendral/guides first (each Markdown file of the repo), then of the Card's repo (each Markdown file under
  # `guides/`). A guide repo that the GitHost cannot read stops the review: a rule must never be hidden from it.
  defp rules(card) do
    [repo, _number] = String.split(card, "#", parts: 2)

    with {:ok, universal} <- GitHost.archive(@guides_repo, "master"),
         {:ok, own} <- GitHost.archive(repo, "master") do
      {:ok, Checklist.rules(markdown(universal) ++ CodeReview.guides(own))}
    end
  end

  defp markdown(files),
    do: Enum.sort(for({path, text} <- files, String.ends_with?(path, ".md"), do: {path, text}))
end

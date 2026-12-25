defmodule Conductor.Commands.ReviewCode do
  @moduledoc """
  Runs Conductor's code review of a Card's pull request at one commit, and writes the result as one comment on the Card
  (conductor#165; guides/architecture/validation-and-review.md, section 5). It is the fix Command of the Check
  `CodeReviewPassed`. The CommandPicker picks it once for each commit, and ObanUniqueJob drops a repeat.

  It reads the Card's signed review comments first (`GitHost.markers/1`, conductor#760), and runs no review when one of that commit exists already: without a request, a
  saved result is never sampled again. A request to run `CodeReviewPassed` again names its key in the job (`again`,
  conductor#322): the time of a person's request, or the digest of a changed Card text (conductor#707). With it,
  ReviewCode reviews the commit once more, the judge reads the history as it is, and the marker names that key, so the
  review answers the request (conductor#473). A changed text that a review of the commit read already gets no other. It
  runs none either when the pull request has a newer commit; the review of that commit comes with its own Event. When the newest review passed and its fingerprint equals that of the commit (the Card spec and
  the pull request's own change, `CodeReview.inputs/1` and `CodeReview.own_change/1`), it writes that pass again for
  the commit and calls no Reviewer (`Comment.carried/3`, conductor#590, conductor#651): an update of the branch from
  master keeps its pass, even when master changed the RULE rows or the line numbers of the pull request's files. A
  review runs only when it can change the verdict. A request to run the Check again always calls the Reviewer. Otherwise it takes the Card spec from the job, the Card text of the Facts
  (`CommandPicker.with_card_text/2`, conductor#526), so it reviews against the text that the Checks passed, and reads
  the diff and the guides of dendral/guides and of the Card's repo
  at master (each section with a `(checked by review: ...)` line is a RULE row, conductor#300), leaves the recorded test answers out of the diff (`CodeReview.reviewable_diff/1`; the citation check and
  the fingerprint read the same diff), calls the Reviewer once, reads the Guides at the commit when an `ENFORCED` row quotes a Rule (conductor#287), and judges the answer with `Conductor.Core.CodeReview`: the closed checklist, the
  citation check, the shrinking blocking set and the budget. The comment ends with the marker that the GitHost Sensor
  reads back as the Card's `CodeReview` Fact.

  It asks the Authorizer first; only the system Scope and the Owner may run the code review.
  """

  use Conductor.Command,
    name: :review_code,
    moves_card: true,
    params: [card: "card", head: "head", card_text: "card_text"],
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
  Reviews the pull request of `card` at `head` once against `card_text`, the Card text of the Facts, and writes the
  review on the Card, when `scope` may. With `again`, it reviews `head` even when a review of it exists.
  """
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:head) => String.t(),
          required(:card_text) => String.t(),
          optional(:again) => String.t()
        }) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head} = params) do
    with :ok <- Authorizer.authorize(scope, :review_code, card),
         {:ok, %{texts: comments}} <- GitHost.markers(card),
         history = Comment.reviews(card, comments),
         false <- reviewed?(history, params),
         {:ok, %{number: number, head: ^head}} <- GitHost.pull_request(card) do
      review(params, number, history)
    else
      # A review of this commit exists and no request asks for another, or the pull request moved on: nothing to review.
      true -> :ok
      {:ok, _newer_or_none} -> :ok
      error -> error
    end
  end

  # Whether a review of the commit exists and no request asks to review it again (conductor#322). A review that answered
  # the request of this job counts too: a job that a Deploy stopped after its comment writes no second one
  # (conductor#696). So does a review that read the changed Card text whose digest the job names (conductor#707).
  defp reviewed?(history, %{head: head, again: at}) when is_binary(at),
    do: Enum.any?(history, &(&1.commit == head and at in [&1.again, &1.spec]))

  defp reviewed?(history, %{head: head}), do: Enum.any?(history, &(&1.commit == head))

  defp review(params, number, history) do
    with {:ok, prepared} <- prepare(params, number),
         do: carry_or_review(carried(params, prepared, history), params, prepared, history)
  end

  # Writes the pass `pass` again for the commit, or calls the Reviewer when no pass carries (conductor#590).
  defp carry_or_review(%{} = pass, %{card: card, head: head}, prepared, _history),
    do: GitHost.add_marker(card, Comment.carried(pass, head, prepared.fingerprint))

  defp carry_or_review(nil, %{card: card, head: head} = params, prepared, history) do
    with {:ok, answer} <- Reviewer.review(card, prepared.inputs),
         {:ok, rule_guides} <- rule_guides(card, head, prepared.items),
         do: write(params, prepared, answer, history, rule_guides)
  end

  # The newest review when it passed with the fingerprint of this commit and no request asks for another review, or
  # nil (conductor#590, conductor#651).
  defp carried(%{again: _at}, _prepared, _history), do: nil

  defp carried(_params, %{fingerprint: fingerprint}, history) do
    case Enum.at(history, -1) do
      %{verdict: "pass", inputs: ^fingerprint} = pass -> pass
      _other -> nil
    end
  end

  # Judges the Reviewer's answer, and writes the review on the Card with its marker.
  defp write(%{card: card, head: head} = params, prepared, answer, history, rule_guides) do
    %{items: items, inputs: inputs, fingerprint: fingerprint} = prepared

    result =
      answer.text
      |> CodeReview.judge(items, inputs, history, rule_guides)
      |> CodeReview.with_spec(inputs.spec)

    GitHost.add_marker(card, Comment.text(result, head, fingerprint, params[:again]))
  end

  # The checklist of the Card text of the job and of the RULE rows, the fingerprint of the review (the Card spec and the
  # pull request's own change), and the inputs of the Reviewer: the commit, the Card spec, the checklist and the
  # reviewable diff.
  defp prepare(%{card: card, head: head, card_text: spec}, number) do
    with {:ok, diff} <- GitHost.diff(card, number),
         {:ok, rules} <- rules(card) do
      items = Checklist.items(spec, rules)
      diff = CodeReview.reviewable_diff(diff)

      {:ok,
       %{
         items: items,
         fingerprint: CodeReview.inputs(spec: spec, diff: CodeReview.own_change(diff)),
         inputs: %{commit: head, spec: spec, checklist: Checklist.text(items), diff: diff}
       }}
    end
  end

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

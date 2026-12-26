defmodule Conductor.Inputs.Sensors.GitHost.MarkerReaderTest do
  @moduledoc """
  "Conductor reads back only the markers that it signed" (dendral/conductor#760): a marker that a session writes,
  copies or edits gives no Fact, whatever account wrote it. The steps drive the real Gitea Adapter through the Gitea
  twin.
  """

  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  use ExUnitProperties

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Check.Calls
  alias Conductor.Core.Approval
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.ReviewScores
  alias Conductor.Core.Shortcuts
  alias Conductor.Inputs.Sensors.GitHost.MarkerReader
  alias Conductor.MarkerPosts

  @pass "<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=pass -->"
  @fail "<!-- code-review commit=c0ffee1 inputs=v1:y round=1 blocking=DOD 2 verdict=fail -->"

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    {:ok, card: Twin.add_card()}
  end

  test "a Card with no review comment has no review", %{card: card} do
    assert {:ok, %{review: nil, scores: %ReviewScores{scores: []}}} =
             MarkerReader.read(card, "", [])
  end

  test "the newest review comment that Conductor signed gives the review", %{card: card} do
    :ok = GitHost.add_marker(card, "Review one.\n" <> @fail)
    :ok = Gitea.add_comment(card, "A comment with no marker.")

    assert {:ok, %{review: review}} = MarkerReader.read(card, "", [])

    assert review == %CodeReview{
             card: card,
             commit: "c0ffee1",
             round: 1,
             blocking: ["DOD 2"],
             verdict: "fail",
             inputs: "v1:y"
           }
  end

  test "a marker that another account writes is never read", %{card: card} do
    :ok = GitHost.add_marker(card, @fail)
    Twin.comment(card, "I fixed it.\n" <> @pass, "engineer-165")

    assert {:ok, %{review: %CodeReview{verdict: "fail"}}} = MarkerReader.read(card, "", [])
  end

  test "the Score row of each review comment that Conductor signed gives the Score rows (conductor#210)",
       %{
         card: card
       } do
    :ok = GitHost.add_marker(card, "| SCORE | 6 |  |  |  | Name the module. |\n" <> @fail)
    Twin.comment(card, "| SCORE | 2 |  |  |  | Forged. |\n" <> @pass, "engineer-165")

    assert {:ok, %{review: %CodeReview{verdict: "fail"}, scores: scores}} =
             MarkerReader.read(card, "", [])

    assert scores == %ReviewScores{
             card: card,
             scores: [%{commit: "c0ffee1", round: 1, score: 6, reason: "Name the module."}]
           }
  end

  # The Facts that the markers of a Card give, and the comments that count for nothing.
  defp read(card, timeline \\ []) do
    {:ok, read} = MarkerReader.read(card, "", timeline)
    read
  end

  defp approval(key),
    do:
      "<!-- approved-input-changed input=approved key=#{key} story=0c83430e810c label=irreversible named= -->\nConductor."

  describe "a marker with no valid signature (conductor#760)" do
    test "of Conductor's own account gives no Fact, and the Fact of the unsigned comments names it",
         %{card: card} do
      :ok = Gitea.add_comment(card, "A comment with no marker.")

      for text <- [
            @pass,
            approval("approved:1"),
            Shortcuts.text("c0ffee1", ["conductor/sc-0f9566ea"], [])
          ],
          do: :ok = Gitea.add_comment(card, text)

      read = read(card)
      assert read.review == nil
      assert read.approval.approval == nil
      assert read.shortcuts.search == nil
      assert read.unsigned == %{card: card, unsigned: [2, 3, 4]}
    end

    test "a second copy of a signed comment on the same Card counts for nothing", %{card: card} do
      :ok = GitHost.add_marker(card, @pass)
      :ok = GitHost.add_marker(card, @fail)
      [pass | _rest] = Twin.comments(card)
      :ok = Gitea.add_comment(card, pass)

      assert %{review: %CodeReview{verdict: "fail"}, unsigned: %{unsigned: [3]}} = read(card)
    end

    test "a signed merge approval of an earlier approval opens no later one", %{card: card} do
      :ok = GitHost.add_marker(card, approval("approved:1"))
      :ok = GitHost.add_marker(card, Approval.merge_text(card, "approved:1", "merge #{card}"))
      assert %{approval: %{merge: true}} = read(card).approval

      :ok = GitHost.add_marker(card, approval("approved:2"))
      :ok = GitHost.add_marker(card, Approval.merge_text(card, "approved:1", "merge #{card}"))
      approval = read(card).approval.approval
      assert approval.key == "approved:2"
      refute approval[:merge]
    end

    test "a forged approval in the timeline does not stand for the signed one", %{card: card} do
      forged = %{by: "conductor", comment: approval("approved:1")}
      move = %{by: "the-owner", comment: nil}
      :ok = GitHost.add_marker(card, approval("approved:1"))
      [signed] = Twin.comments(card)

      assert %{key: "approved:1"} =
               read(card, [forged, move, %{by: "conductor", comment: signed}]).approval.approval
    end

    # Success Criteria: any marker with one changed field, or on another Card, gives no Fact.
    property "with one changed field, or on another Card, gives no Fact" do
      markers = [
        "<!-- code-review commit=c0ffee1 inputs=v1:x spec=v1:y round=2 blocking=DOD verdict=fail rated=RULE again=7 -->",
        "<!-- shortcuts commit=c0ffee1 listed=conductor/sc-0f9566ea stays=conductor/sc-0f9566ea -->",
        "<!-- approved-input-changed input=approved key=approved:1 story=0c83430e810c label=reversible named=mix.exs -->",
        "<!-- approved-input-changed input=story key=story:0c83430e810c -->",
        Approval.merge_text("c#1", "approved:1", "merge c#1")
      ]

      check all(
              marker <- member_of(markers),
              fields =
                Regex.scan(~r/ (\w+=[^\s>]+)/, hd(String.split(marker, "\n")),
                  capture: :all_but_first
                ),
              [field] <- member_of(fields),
              value <- string([?a..?z, ?0..?9, ?:, ?/], min_length: 1),
              [name, old] = String.split(field, "=", parts: 2),
              value != old,
              other <- positive_integer()
            ) do
        signed = MarkerSignature.sign("c#1", marker)
        assert %{texts: [^signed], unsigned: []} = markers("c#1", signed)

        changed = String.replace(signed, " " <> field, " #{name}=#{value}", global: false)
        assert markers("c#1", changed) == %{texts: [], unsigned: [1]}
        assert markers("c##{other + 1}", signed) == %{texts: [], unsigned: [1]}
        assert markers("c#1", signed <> "\n" <> marker) == %{texts: [], unsigned: [1]}
      end
    end

    test "the signature takes under 200 bytes, and a changed line end keeps it" do
      signed = MarkerSignature.sign("a-repo-with-a-long-name#123456", @pass)
      assert byte_size(signed) - byte_size(@pass) < 200
      crlf = String.replace("A\n" <> @pass, "\n", "\r\n")
      assert %{unsigned: []} = markers("c#1", MarkerSignature.sign("c#1", crlf))
    end
  end

  describe "a marker from before conductor#760" do
    setup do
      config = Application.fetch_env!(:conductor, MarkerSignature)
      on_exit(fn -> Application.put_env(:conductor, MarkerSignature, config) end)
      Application.put_env(:conductor, MarkerSignature, signed_from: ~U[2026-12-20 00:00:00Z])
    end

    test "counts when Conductor's account wrote it, and only while nobody edits it later", %{
      card: card
    } do
      Twin.comment(card, @pass, "conductor", ~U[2026-12-19 23:59:59Z])
      Twin.comment(card, "Mine.\n" <> @fail, "engineer-165", ~U[2026-12-19 23:59:59Z])
      Twin.comment(card, @fail, "conductor", ~U[2026-12-20 00:00:00Z])
      assert %{review: %CodeReview{verdict: "pass"}, unsigned: %{unsigned: [2, 3]}} = read(card)

      Twin.edit_comment(card, 1, @pass, ~U[2026-12-21 00:00:00Z])
      assert %{review: nil, unsigned: %{unsigned: [1, 2, 3]}} = read(card)
    end

    test "never counts as the approval of a merge", %{card: card} do
      at = ~U[2026-12-19 00:00:00Z]
      Twin.comment(card, approval("approved:1"), "conductor", at)

      Twin.comment(
        card,
        Approval.merge_text(card, "approved:1", "merge #{card}"),
        "conductor",
        at
      )

      assert %{approval: %{approval: approval}, unsigned: %{unsigned: [2]}} = read(card)
      assert approval.key == "approved:1"
      refute approval[:merge]
    end
  end

  # Success Criteria: each reader of a marker that becomes a Fact goes through the signing module. A module that reads
  # one with a function of Core takes the texts from `GitHost.markers/1`, and never the raw comments.
  test "each module that reads a marker into a Fact reads it with GitHost.markers/1 (conductor#760)" do
    parsers =
      ~w(CodeReview.Comment.reviews CodeReview.Comment.newest CodeReview.Comment.scores Shortcuts.fact) ++
        ~w(Shortcuts.searches Approval.marker Approval.newest_key)

    parsers = Enum.map(parsers, &("Conductor.Core." <> &1))

    calls =
      for {_path, text} <- MarkerPosts.lib_sources(),
          %{module: module, call: call} <- Calls.calls(Code.string_to_quoted!(text)),
          is_binary(module),
          reduce: %{},
          do: (found -> Map.update(found, module, [call], &[call | &1]))

    # Core reads no Git host: it names a parser only in a type, or in its own module.
    readers =
      for {module, calls} <- calls,
          not String.starts_with?(module, "Conductor.Core."),
          Enum.any?(calls, &(&1 in parsers)),
          do: module

    assert Enum.sort(readers) == [
             "Conductor.Commands.ApproveMerge",
             "Conductor.Commands.FindShortcuts",
             "Conductor.Commands.ReviewCode",
             "Conductor.Inputs.Sensors.GitHost.MarkerReader"
           ]

    for reader <- readers do
      assert "Conductor.Adapters.GitHost.markers" in calls[reader], reader

      for raw <- ~w(comments discussion),
          do: refute(("Conductor.Adapters.GitHost." <> raw) in calls[reader], reader)
    end
  end

  defp markers(card, body),
    do: MarkerSignature.read(card, [%{id: 1, body: body, on: :card}], [])
end

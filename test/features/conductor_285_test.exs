defmodule Conductor.Features.Conductor285Test do
  # dendral/conductor#285: a pull request that records test answers gets its code review. The steps drive the real
  # ReviewCode Command and the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex);
  # the test Reviewer (test/support/fake_reviewer.ex) records the prompt it reads and passes the review.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-285.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Test.CardText

  @cassette "test/cassettes/gitea_board.json"
  @answer_lines 15_000

  # A code file of the pull request, whose every line the Reviewer must read.
  @code """
  defmodule Report do
    def lines(card), do: [card]
    def title(card), do: "Report of " <> card
  end
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  defgiven ~r/^a pull request that adds a recorded answer of 15,000 lines and one code file\z/,
           _,
           _ do
    card = Twin.add_card("cassette-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex", @cassette])
    Twin.diff(card, added("lib/report.ex", @code) <> added(@cassette, answer()))
    Twin.ci(card, "success")
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor reviews it\z/, _, %{card: card} do
    for _n <- 1..3, do: tick(card)
    assert [{prompt, _ask}] = FakeReviewer.calls(card)
    {:ok, %{prompt: prompt}}
  end

  defthen ~r/^the prompt that the Reviewer reads holds every line of the code file\z/,
          _,
          %{prompt: prompt} do
    assert prompt =~ "+++ b/lib/report.ex"
    for line <- String.split(@code, "\n", trim: true), do: assert(prompt =~ "+" <> line)
  end

  defthen ~r/^it holds one line with the recorded answer's path and line count\z/,
          _,
          %{prompt: prompt} do
    assert [line] = prompt |> String.split("\n") |> Enum.filter(&(&1 =~ @cassette))
    assert line =~ "#{@answer_lines} lines"
  end

  defthen ~r/^it holds no line of the recorded answer\z/, _, %{prompt: prompt} do
    refute prompt =~ "recorded-answer-line"
    refute prompt =~ "+++ b/" <> @cassette
  end

  defthen ~r/^the Card gets the review comment\z/, _, %{card: card} do
    assert [review] = Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))
    assert review =~ "commit=c0ffee1 "
    assert review =~ "verdict=pass"
  end

  # The recorded answer: @answer_lines lines of JSON, each one unique.
  defp answer,
    do: Enum.map_join(1..@answer_lines, "\n", &~s({"recorded-answer-line": #{&1}},)) <> "\n"

  # The part of a git diff that adds the file `path` with the text `text`.
  defp added(path, text) do
    lines = String.split(text, "\n", trim: true)

    """
    diff --git a/#{path} b/#{path}
    new file mode 100644
    --- /dev/null
    +++ b/#{path}
    @@ -0,0 +1,#{length(lines)} @@
    """ <> Enum.map_join(lines, "", &"+#{&1}\n")
  end

  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end
end

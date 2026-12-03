defmodule Conductor.Features.Conductor55Test do
  # dendral/conductor#55: the reusable guides live in dendral/guides, and Conductor points to it.
  # Scenario 1 runs the real start hook of .claude/settings.json (scripts/guides-start.sh) against a local git repo in
  # place of dendral/guides, so the test needs no network. The other scenarios read the real AGENTS.md: each of its
  # three tables (what, why, how) gives one cell for each level (universal, stack, repo, task). They carry @agents_md:
  # the Owner pastes the new AGENTS.md himself, and test/test_helper.exs excludes them until then.
  # Scenario 2 runs in dendral/guides (scripts/test-guides.sh), where the guide lives.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-55.feature"

  alias Conductor.SharedGuides

  @moduletag :tmp_dir

  # Scenario: One change reaches every repo

  defgiven ~r/^the shared guides repo\z/, _, %{tmp_dir: tmp} do
    origin =
      SharedGuides.origin(tmp, %{
        "communication-style-guide.md" => "Old rule.\n",
        "testing.md" => "Old test.\n"
      })

    cache = Path.join(tmp, "cache")
    # A session started before the change: its cache holds the old text.
    assert {_out, 0} = SharedGuides.start_hook(origin, cache)
    assert File.read!(Path.join(cache, "testing.md")) == "Old test.\n"
    {:ok, %{origin: origin, cache: cache}}
  end

  defwhen ~r/^the Owner changes a reusable guide there\z/, _, %{origin: origin, tmp_dir: tmp} do
    SharedGuides.change(origin, tmp, %{
      "communication-style-guide.md" => "New rule.\n",
      "testing.md" => "New test.\n"
    })

    :ok
  end

  defthen ~r/^each repo that points to the shared repo reads the new text\z/, _, %{
    origin: origin,
    cache: cache
  } do
    assert {out, 0} = SharedGuides.start_hook(origin, cache)
    assert out =~ "New rule."
    refute out =~ "Old rule."
    assert out =~ Path.join(cache, "testing.md")
    assert File.read!(Path.join(cache, "testing.md")) == "New test.\n"
  end

  # Scenario: An Engineer understands what it is doing, why, and how

  defgiven ~r/^an Engineer that starts in a repo with a Card\z/, _, _ do
    # The Engineer's first prompt sends it to AGENTS.md first.
    assert File.read!("priv/prompts/engineer/first.md") =~ "First read AGENTS.md"
    {:ok, %{role: :engineer}}
  end

  defgiven ~r/^the TechLead that starts in a repo\z/, _, _ do
    {:ok, %{role: :tech_lead}}
  end

  defwhen ~r/^it reads AGENTS.md\z/, _, _ do
    {:ok, %{agents: SharedGuides.agents_md(File.read!("AGENTS.md"))}}
  end

  defthen ~r/^it finds what it is doing: its Card\z/, _, %{agents: agents} do
    assert agents.what.task =~ "Card"
  end

  defthen ~r/^it finds what it is doing: its first prompt\z/, _, %{agents: agents} do
    assert agents.what.task =~ "first prompt"
  end

  defthen ~r/^it finds why: the Owner's goals and values\z/, _, %{agents: agents} do
    assert SharedGuides.guides_url("goals.md") in agents.why.universal_links
    assert agents.why.task =~ "Story"
  end

  defthen ~r/^it finds how: the guides, with the details of the workflows, testing and communication\z/,
          _,
          %{agents: agents} do
    for guide <- ["communication-style-guide.md", "how-we-work.md", "testing.md"] do
      assert SharedGuides.guides_url(guide) in agents.how.universal_links
    end

    assert agents.how.stack =~ "dendral/app-template"
    assert Enum.all?(agents.how.repo_links, &File.exists?/1)
    assert "guides/architecture/" in agents.how.repo_links
  end

  # Scenario: An agent puts a new piece of information in the one guide where it belongs

  defgiven ~r/^an agent with a new piece of information\z/, _, _ do
    # The example of card 63: how the Gitea twin test helper works.
    {:ok, %{info: "How the Gitea twin test helper works"}}
  end

  defthen ~r/^it can tell if the information is general, true for every task and project, or specific to this project\z/,
          _,
          %{agents: agents} do
    assert (SharedGuides.guides_url("README.md") <> "#where-a-new-piece-of-information-goes") in agents.placement_links
  end

  defthen ~r/^it puts general information in the matching shared guide\z/, _, %{agents: agents} do
    assert Enum.any?(
             agents.how.universal_links,
             &String.starts_with?(&1, SharedGuides.guides_url(""))
           )
  end

  defthen ~r/^it puts project-specific information in the matching guide of the repo\z/, _, %{
    agents: agents
  } do
    assert "docs/decisions/README.md" in agents.how.repo_links
  end

  defthen ~r/^the information is written in that one guide only, so the knowledge is not duplicated\z/,
          _,
          %{agents: agents} do
    # AGENTS.md holds links only: no how-to of a test helper, such as the cassettes or the Gitea twin of card 63.
    for how_to <- ["req_cassette", "Gitea twin", "filter_request_headers", "Cabbage.Feature"] do
      refute agents.text =~ how_to
    end

    # Conductor keeps no copy of a guide of dendral/guides.
    assert SharedGuides.copies(".") == []
  end
end

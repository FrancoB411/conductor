defmodule Conductor.Features.Conductor442Test do
  # dendral/conductor#442: the first line of the README reads "Conductor helps your agents finish the job.", and the
  # old, longer sentence is gone from the app, the README and the approved design. The heading of the landing page read
  # the same until conductor#656 gave it the promise of three parts.
  # The scenario of conductor#364 checks the same heading in a real browser; this one reads the page that the Endpoint
  # serves, and the files that a reader opens. test/fixtures/conductor_389/README.md, the README text that the Owner
  # approved for conductor#389, takes the new sentence too: the Owner approved this change on this Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-442.feature"

  import Phoenix.ConnTest

  @endpoint ConductorWeb.Endpoint
  @root Path.expand("../..", __DIR__)
  @files ["lib/**/*.{ex,heex}", "README.md", "test/visual/designs/*.html"]

  # Scenario: The heading reads the new sentence

  defgiven ~r/^the landing page\z/, _, _ do
    {:ok, %{path: "/landing"}}
  end

  defwhen ~r/^a reader opens it\z/, _, %{path: path} do
    {:ok, %{page: build_conn() |> get(path) |> html_response(200)}}
  end

  defthen ~r/^a heading reads "Your agents do the work\. Conductor makes sure they\.\.\."\z/,
          _,
          %{
            page: page
          } do
    headings =
      page
      |> LazyHTML.from_document()
      |> LazyHTML.query("h1, h2, h3")
      |> Enum.map(&(&1 |> LazyHTML.text() |> String.split() |> Enum.join(" ")))

    assert "Your agents do the work. Conductor makes sure they..." in headings
    :ok
  end

  defthen ~r/^no page, README or design reads "finish the job the way you asked"\z/, _, %{
    page: page
  } do
    refute page =~ "the way you asked"

    readers =
      for pattern <- @files,
          file <- Path.wildcard(Path.join(@root, pattern)),
          file |> File.read!() |> String.split() |> Enum.join(" ") =~
            "finish the job the way you asked",
          do: Path.relative_to(file, @root)

    assert readers == []
    :ok
  end
end

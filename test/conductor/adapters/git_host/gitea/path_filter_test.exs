defmodule Conductor.Adapters.GitHost.Gitea.PathFilterTest do
  # dendral/conductor#449: the paths and paths-ignore filters of a pull_request event, by the glob rules of Gitea
  # Actions (nektos/act workflowpattern).
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea.PathFilter

  defp glob?(pattern, file), do: PathFilter.runs?(%{"paths" => [pattern]}, [file])

  test "* matches inside one folder, ** across folders, and **/ any folders or none" do
    assert glob?("docs/*", "docs/a.md")
    refute glob?("docs/*", "docs/sub/a.md")
    assert glob?("docs/**", "docs/sub/a.md")
    assert glob?("**.js", "assets/js/app.js")
    assert glob?("**/README.md", "README.md")
    assert glob?("**/README.md", "a/b/README.md")
    refute glob?("**/README.md", "a/README.md.bak")
    assert glob?("*.ex", "mix.ex")
    refute glob?("*.ex", "lib/a.ex")
  end

  test "?, + and a set act as in a regular expression; other signs match only themselves" do
    assert glob?("a.jsx?", "a.js")
    assert glob?("a.jsx?", "a.jsx")
    assert glob?("v[0-9]+.txt", "v12.txt")
    refute glob?("a.md", "abmd")
    assert glob?("a[b", "a[b")
    assert glob?("a\\*b", "a*b")
    refute glob?("a\\*b", "axb")
    assert glob?("scripts/visual-landing.sh", "scripts/visual-landing.sh")
  end

  test "paths starts the event when one changed file matches" do
    event = %{"paths" => ["test/visual/**"]}
    assert PathFilter.runs?(event, ["Makefile", "test/visual/landing.spec.mjs"])
    refute PathFilter.runs?(event, ["Makefile", "scripts/tunnels.sh"])
    refute PathFilter.runs?(event, [])
  end

  test "paths-ignore starts the event when one changed file is not ignored" do
    event = %{"paths-ignore" => ["docs/**", "**.md"]}
    assert PathFilter.runs?(event, ["docs/a.md", "lib/a.ex"])
    refute PathFilter.runs?(event, ["docs/a.png", "README.md"])
    refute PathFilter.runs?(event, [])
  end

  test "a ! pattern takes back the match of the patterns before it, and the last match decides" do
    paths = %{"paths" => ["docs/**", "!docs/drafts/**"]}
    assert PathFilter.runs?(paths, ["docs/guide.md"])
    refute PathFilter.runs?(paths, ["docs/drafts/a.md"])

    ignore = %{"paths-ignore" => ["docs/**", "!docs/api/**"]}
    assert PathFilter.runs?(ignore, ["docs/api/a.md"])
    refute PathFilter.runs?(ignore, ["docs/a.md"])

    assert PathFilter.runs?(%{"paths" => ["!docs/**", "docs/**"]}, ["docs/a.md"])
  end

  test "an event with no filter, or with types and branches only, always starts" do
    assert PathFilter.runs?(nil, [])
    assert PathFilter.runs?(%{"branches" => ["master"]}, ["a"])
    assert PathFilter.runs?("opened", [])
  end
end

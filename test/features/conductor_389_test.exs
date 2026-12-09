defmodule Conductor.Features.Conductor389Test do
  # dendral/conductor#389: the README speaks to the public, and the repo carries an MIT license. The Owner approved the
  # README text word for word; test/fixtures/conductor_389/README.md holds that text. Each detail that the old README
  # held moved to a guide or to AGENTS.md: the start steps to guides/start.md, the Develop detail to
  # guides/architecture/changing-code.md.
  # The second scenario builds the public site with `mix site.build` (test/support/built_site.ex), as card 375 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-389.feature"

  alias Conductor.BuiltSite

  @moduletag {:timeout, :timer.minutes(3)}

  # Each detail of the old README: what it says, the file that holds it now, and a pattern of its words. Each file is
  # a page of the Docs (`mix docs`) or AGENTS.md.
  @details [
    {"Nix gives the tools that flake.lock pins", "guides/start.md", ~r/flake\.lock/},
    {"the Conductor home and the copy of .env.example", "guides/start.md",
     ~r/mkdir -p ~\/conductor && cp \.env\.example ~\/conductor\/\.env/},
    {"the required values of the .env", "guides/start.md", ~r/Linux user.*Git host URL.*token/s},
    {"the one-time setup of the root helper", "guides/start.md",
     ~r/scripts\/setup-session-helper\.sh on/},
    {"make start starts the tmux session conductor with the Poller on", "guides/start.md",
     ~r/`tmux` session `conductor`.*Poller/s},
    {"the log of the server", "guides/start.md", ~r/server-blue\.log/},
    {"a restart keeps each Engineer session", "guides/start.md",
     ~r/each Engineer session keeps running/},
    {"make start stops on a setting with no value, and with no Nix", "guides/start.md",
     ~r/each setting that has no value/},
    {"the boot start", "guides/start.md",
     ~r/conductor\.service.*journalctl --user -u conductor.*enable-linger.*make boot-off.*make boot-on.*WSL/s},
    {"make start opens the start page in a browser", "guides/start.md",
     ~r/wslview.*xdg-open.*no browser/s},
    {"the front door and make status", "guides/start.md", ~r/front door.*make status/s},
    {"each copy reads the .env at its start", "guides/start.md", ~r/reads it again/},
    {"Conductor runs on one machine only", "guides/start.md", ~r/one machine only/},
    {"a change to the start goes in Conductor.Start", "guides/architecture/changing-code.md",
     ~r/`Conductor\.Start`.*scripts\/start\.sh.*"The start command"/s},
    {"the stack of the app", "guides/architecture/changing-code.md",
     ~r/Phoenix 1\.8.*sqlite3.*app template.*Tailwind v4.*daisyUI.*Oban.*Credo.*Boundary.*Mimic/s},
    {"mix phx.server serves on port 4000", "guides/architecture/changing-code.md", ~r/port 4000/},
    {"mix docs builds the Docs", "guides/architecture/changing-code.md",
     ~r/`mix docs`.*priv\/static\/docs/s},
    {"mix site.build builds the public site", "guides/architecture/changing-code.md",
     ~r/`mix site\.build`.*site\/Dockerfile/s},
    {"the template names", "guides/architecture/changing-code.md",
     ~r/\.gitea\/template.*scripts\/check-template-names\.sh/s},
    {"the start command migrates, then serves", "guides/architecture/changing-code.md",
     ~r/\/app\/bin\/migrate && exec \/app\/bin\/server.*scripts\/check-migrate-on-start\.sh/s}
  ]

  # Scenario: The README is the approved text

  defgiven ~r/^the approved README text of this Card\z/, _, _ctx do
    {:ok, %{approved: File.read!("test/fixtures/conductor_389/README.md")}}
  end

  defwhen ~r/^a reader opens README\.md\z/, _, _ctx do
    {:ok, %{readme: File.read!("README.md")}}
  end

  defthen ~r/^it is exactly that text\z/, _, %{approved: approved, readme: readme} do
    assert readme == approved

    # No link points to the Git host of the team. The start page, http://127.0.0.1:4010, is the reader's own machine.
    links = for [_, url] <- Regex.scan(~r/\]\(([^)]+)\)/, readme), do: url
    assert links != []
    assert Enum.reject(links, &(&1 =~ ~r/127\.0\.0\.1|localhost|gitea/i)) == links
    assert Regex.scan(~r/127\.0\.0\.1:\d+/, readme) == [["127.0.0.1:4010"]]
  end

  # Scenario: No detail is lost

  defgiven ~r/^each detail that the old README held\z/, _, _ctx do
    {:ok, %{details: @details}}
  end

  defwhen ~r/^the README drops it\z/, _, %{details: details} do
    readme = File.read!("README.md")
    kept = for {name, _file, pattern} <- details, readme =~ pattern, do: name
    assert kept == [], "The README still holds: #{Enum.join(kept, ", ")}"
    :ok
  end

  defthen ~r/^the Docs or AGENTS\.md still state it, and the Docs page that the README links holds the full start steps\z/,
          _,
          %{details: details} do
    docs = Mix.Project.config()[:docs][:extras] |> Enum.map(&extra_path/1)

    lost =
      for {name, file, pattern} <- details,
          file not in ["AGENTS.md" | docs] or not (File.read!(file) =~ pattern),
          do: "#{name} (#{file})"

    assert lost == [], "No Docs page holds: #{Enum.join(lost, "; ")}"

    # The README links the Docs of the public site. The site builds the start guide as a page of the Docs, and
    # /docs/ opens the README page, which links the start guide.
    assert File.read!("README.md") =~ "(https://conductor.dendral.net/docs/)"
    site = BuiltSite.build()
    start = File.read!(Path.join(site, "docs/start.html"))

    for step <- ["mkdir -p ~/conductor", "setup-session-helper.sh", "make start"],
        do: assert(start =~ step, "docs/start.html lacks #{step}")

    # ExDoc fills the sidebar of each page, the README page too, from one script that lists each page.
    [_, main] = Regex.run(~r/url=([^"]+)"/, File.read!(Path.join(site, "docs/index.html")))
    page = File.read!(Path.join(site, "docs/" <> main))
    [_, sidebar] = Regex.run(~r/src="(dist\/sidebar_items-[^"]+)"/, page)
    assert File.read!(Path.join(site, "docs/" <> sidebar)) =~ ~s("id":"start")
  end

  # Scenario: The license

  defgiven ~r/^the copyright line of this Card\z/, _, _ctx do
    {:ok, %{copyright: "Copyright (c) 2026 Alton Atland LLC"}}
  end

  defwhen ~r/^a reader opens LICENSE\z/, _, _ctx do
    {:ok, %{license: File.read!("LICENSE")}}
  end

  defthen ~r/^it is the MIT license text with that copyright line\z/, _, %{
    copyright: copyright,
    license: license
  } do
    assert license == mit(copyright)
  end

  defp extra_path({path, _opts}), do: path
  defp extra_path(path), do: path

  # The MIT license text, as the Open Source Initiative gives it.
  defp mit(copyright) do
    """
    MIT License

    #{copyright}

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """
  end
end

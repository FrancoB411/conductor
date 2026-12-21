defmodule Conductor.Features.Conductor389Test do
  # dendral/conductor#389: the README speaks to the public, and the repo carries an MIT license. The Owner approved the
  # README text word for word; test/fixtures/conductor_389/README.md holds that text. Each detail that the old README
  # held moved to a guide: the start steps to guides/start.md, the Develop detail to
  # guides/architecture/changing-code.md. The test checks the structure only: each page is a page of the Docs, the
  # built site serves it, and the start page holds the commands of the steps. The code review keeps the words of each
  # moved detail (the pull request lists each detail and its page), so a rewording of a guide never fails this test.
  # The second scenario builds and serves the public site with `mix site.build` (test/support/built_site.ex), as card
  # 375 does. The test of conductor#115 runs the steps of the start guide.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-389.feature"

  alias Conductor.BuiltSite

  @moduletag {:timeout, :timer.minutes(3)}

  # The pages that hold the detail of the old README, and the page of each in the Docs.
  @pages %{
    "guides/start.md" => "start.html",
    "guides/architecture/changing-code.md" => "changing-code.html"
  }

  # The commands of the full start steps.
  @start_commands ["mkdir -p ~/conductor", "setup-session-helper.sh", "conductor start"]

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
    {:ok, %{pages: @pages}}
  end

  defwhen ~r/^the README drops it\z/, _, _ctx do
    # The README holds no step as a shell block: it names `make start` and links the start guide.
    readme = File.read!("README.md")
    refute readme =~ "```sh"
    assert readme =~ "(https://conductor.dendral.net/docs/start.html)"
    :ok
  end

  defthen ~r/^the Docs or AGENTS\.md still state it, and the Docs page that the README links holds the full start steps\z/,
          _,
          %{pages: pages} do
    extras = Mix.Project.config()[:docs][:extras] |> Enum.map(&extra_path/1)
    site = BuiltSite.serve()

    for {file, page} <- pages do
      assert file in extras, "#{file} is no page of the Docs"
      served = Req.get!(site <> "/docs/" <> page, redirect: false, retry: false)
      assert served.status == 200, "/docs/#{page} answers #{served.status}"
    end

    start = Req.get!(site <> "/docs/start.html", redirect: false, retry: false)

    for step <- @start_commands,
        do: assert(start.body =~ step, "/docs/start.html lacks #{step}")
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

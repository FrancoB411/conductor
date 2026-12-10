defmodule Conductor.Features.Conductor421Test do
  # dendral/conductor#421: the image of the public site holds each file that the Docs read. ExDoc reads each Docs extra
  # of mix.exs, and the builder stage of site/Dockerfile gets only the files that its COPY lines name. LICENSE was an
  # extra that no COPY named, so each deploy failed in `mix site.build` and the old site stayed up.
  # CI runs no Docker, so scenario 1 checks the COPY lines of site/Dockerfile as text (Conductor.SiteImage), and then
  # builds and serves the site with `mix site.build` (test/support/built_site.ex), as card 375 does. Scenario 2 shows
  # that the check of test/architecture/site_static_only_test.exs fails on an extra that no COPY names, and names it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-421.feature"

  alias Conductor.BuiltSite
  alias Conductor.SiteImage

  @moduletag {:timeout, :timer.minutes(3)}

  # Scenario: The site builds

  defgiven ~r/^master with LICENSE among the Docs extras\z/, _, _ctx do
    assert "LICENSE" in SiteImage.extras()
    {:ok, %{extras: SiteImage.extras()}}
  end

  defwhen ~r|^Coolify builds site/Dockerfile\z|, _, _ctx do
    # The builder stage gets the files of its COPY lines; mix site.build reads each extra.
    assert SiteImage.copied(SiteImage.dockerfile()) != []
    :ok
  end

  defthen ~r|^mix site\.build succeeds and the site serves /docs/license\.html\z|, _, %{
    extras: extras
  } do
    SiteImage.assert_copies_extras(extras, SiteImage.dockerfile())

    license = Req.get!(BuiltSite.serve() <> "/docs/license.html", redirect: false, retry: false)
    assert license.status == 200, "/docs/license.html answers #{license.status}"
    assert license.body =~ "MIT License"
  end

  # Scenario: A missing extra fails CI

  defgiven ~r|^a Docs extra in mix\.exs that site/Dockerfile does not copy\z|, _, _ctx do
    {:ok, %{extras: SiteImage.extras() ++ ["NOTICE.md", "notes/extra.md"]}}
  end

  defwhen ~r/^CI runs\z/, _, %{extras: extras} do
    # The same assertion that test/architecture/site_static_only_test.exs runs on the extras of mix.exs.
    error =
      assert_raise ExUnit.AssertionError, fn ->
        SiteImage.assert_copies_extras(extras, SiteImage.dockerfile())
      end

    {:ok, %{error: error}}
  end

  defthen ~r/^a test fails and names the file\z/, _, %{error: error} do
    assert error.message =~ "copies no NOTICE.md, notes/extra.md,"
  end
end

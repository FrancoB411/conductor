defmodule Conductor.Architecture.SiteStaticOnlyTest do
  # guides/architecture/ui-and-operations.md, "The public site holds static files only" (conductor#375; Dendral-Platform
  # terraform/conductor-landing/README.md): nginx serves the built folder of the site, and nothing else. Its config
  # passes no request to another server and runs no code, an unknown path answers 404 and never falls back to a page,
  # and the image that Coolify runs is nginx with the built folder. test/features/conductor_375_test.exs serves the
  # built site with these headers and proves that /progress and /controls answer 404.
  # The builder stage of the image holds each file that the Docs read (conductor#421): ExDoc reads each Docs extra of
  # mix.exs, so `mix site.build` fails in the image on an extra that no COPY line names, and the old site stays up.
  # CI builds the site outside the image, so this test reads both files as text.
  use ExUnit.Case, async: true

  alias Conductor.SiteImage

  @nginx File.read!(Path.expand("../../site/nginx.conf", __DIR__))
  @dockerfile File.read!(Path.expand("../../site/Dockerfile", __DIR__))

  # Each nginx directive that hands a request to another server, runs code, or answers another path than the file.
  @forbidden ~w(proxy_pass fastcgi_pass uwsgi_pass scgi_pass grpc_pass memcached_pass upstream rewrite return
                error_page js_content perl lua content_by_lua)

  test "nginx passes no request on and runs no code" do
    directives = for [_, word] <- Regex.scan(~r/^\s*([a-z_]+)/m, strip_comments(@nginx)), do: word

    assert directives -- @forbidden == directives,
           "site/nginx.conf holds #{inspect(directives -- (directives -- @forbidden))}"
  end

  test "each location answers a file of the folder or 404" do
    try_files =
      Regex.scan(~r/^\s*try_files\s+([^;]+);/m, strip_comments(@nginx), capture: :all_but_first)

    locations = Regex.scan(~r/^\s*location\b/m, strip_comments(@nginx))
    # No dollar sign in test/**: Gitea's fill changes it, so the line names it by its code point.
    dollar = <<36>>
    assert try_files == [["#{dollar}uri #{dollar}uri/ =404"]]
    assert length(locations) == 1
  end

  test "the policy of the site lets a page load only files of the site" do
    assert @nginx =~ ~r/add_header Content-Security-Policy "default-src 'self';[^"]*" always;/
  end

  # conductor#420: the preview card of a chat app reads meta tags and fetches the avatar image itself, so the site needs
  # no image of another site: a page of the site loads an image only from the site or a data URL.
  test "the policy of the site lets a page load an image only from the site or a data URL" do
    assert [[sources]] =
             Regex.scan(~r/add_header Content-Security-Policy "[^"]*img-src ([^;"]*)/, @nginx,
               capture: :all_but_first
             )

    assert sources == "'self' data:"
  end

  test "the image is nginx with the built folder only" do
    final_stage = @dockerfile |> String.split(~r/^FROM /m) |> List.last()
    assert final_stage =~ ~r/^nginx:\S+-alpine/
    refute final_stage =~ ~r/^(CMD|ENTRYPOINT|RUN (?!rm -rf))/m
  end

  test "the builder stage copies each Docs extra" do
    SiteImage.assert_copies_extras(SiteImage.extras(), @dockerfile)
  end

  defp strip_comments(conf), do: Regex.replace(~r/#.*$/m, conf, "")
end

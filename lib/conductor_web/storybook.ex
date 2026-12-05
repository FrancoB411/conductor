# The component gallery of Conductor (conductor#248): one story page for each shared part of the screens, in
# storybook/. phoenix_storybook is a dev and test dependency, so this module compiles only where it is loaded, and the
# router serves /storybook only then.
if Code.ensure_loaded?(PhoenixStorybook) do
  defmodule ConductorWeb.Storybook do
    @moduledoc """
    The backend of the Phoenix Storybook of Conductor, at `/storybook` in dev and test. Its stories, in `storybook/`,
    render each part of `ConductorWeb.ScreenComponents` in each of its states, on the one theme of
    `assets/css/app.css`.
    """

    use PhoenixStorybook,
      otp_app: :conductor,
      content_path: Path.expand("../../storybook", __DIR__),
      # URL paths that the app serves: the app's own stylesheet, so the stories use the one theme.
      css_path: "/assets/css/app.css",
      sandbox_class: "conductor-web",
      title: "Conductor"
  end
end

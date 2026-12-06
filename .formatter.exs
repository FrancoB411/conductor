[
  import_deps: [:ecto, :ecto_sql, :phoenix, :let_me],
  subdirectories: ["priv/*/migrations"],
  plugins: [Phoenix.LiveView.HTMLFormatter],
  # `pending "<scenario>"`: a stub test of test/support/pending_feature.ex, written like `test "..."`.
  locals_without_parens: [pending: 1],
  # storybook/: the stories of the component gallery (conductor#248).
  inputs: [
    "*.{heex,ex,exs}",
    "{config,lib,test,storybook}/**/*.{heex,ex,exs}",
    "priv/*/seeds.exs"
  ]
]

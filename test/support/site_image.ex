defmodule Conductor.SiteImage do
  @moduledoc """
  The files that `site/Dockerfile` gives `mix site.build` (conductor#421). The builder stage gets only the files that
  its `COPY` lines name, so ExDoc fails the build of the image on a Docs extra that no `COPY` names. CI builds the site
  outside the image, so `missing_extras/2` reads both files as text and meets that gap with no Docker.
  """

  @dockerfile Path.expand("../../site/Dockerfile", __DIR__)

  @doc "The text of `site/Dockerfile`."
  @spec dockerfile() :: String.t()
  def dockerfile, do: File.read!(@dockerfile)

  @doc "The path of each Docs extra of `mix.exs`."
  @spec extras() :: [Path.t()]
  def extras do
    for extra <- Mix.Project.config()[:docs][:extras] do
      case extra do
        {path, _opts} -> to_string(path)
        path -> to_string(path)
      end
    end
  end

  @doc """
  The source of each `COPY` line of the builder stage, the first stage of the file. A `COPY --from` line copies from
  another stage, not from the repo, so it names no source.
  """
  @spec copied(String.t()) :: [Path.t()]
  def copied(dockerfile) do
    [_before, builder | _later] = String.split(dockerfile, ~r/^FROM /m)

    for [args] <- Regex.scan(~r/^COPY\s+(.+)$/m, builder, capture: :all_but_first),
        words = String.split(args),
        not Enum.any?(words, &String.starts_with?(&1, "--")),
        source <- Enum.drop(words, -1),
        do: String.trim_trailing(source, "/")
  end

  @doc "Fails, and names each file, when a `COPY` of the builder stage names no extra of `extras`."
  @spec assert_copies_extras([Path.t()], String.t()) :: true
  def assert_copies_extras(extras, dockerfile) do
    import ExUnit.Assertions, only: [assert: 2]

    missing = missing_extras(extras, dockerfile)

    assert missing == [],
           "site/Dockerfile copies no #{Enum.join(missing, ", ")}, a Docs extra of mix.exs, so `mix site.build` " <>
             "fails in the image. Add each file, or the folder that holds it, to a COPY line of the builder stage."
  end

  @doc "Each extra that no `COPY` of the builder stage names, by itself or by a folder that holds it."
  @spec missing_extras([Path.t()], String.t()) :: [Path.t()]
  def missing_extras(extras, dockerfile) do
    sources = copied(dockerfile)

    Enum.reject(extras, fn extra ->
      Enum.any?(sources, &(&1 == extra or String.starts_with?(extra, &1 <> "/")))
    end)
  end
end

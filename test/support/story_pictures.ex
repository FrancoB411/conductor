defmodule Conductor.StoryPictures do
  @moduledoc """
  The one run of the Storybook pictures in a browser job (conductor#774). `run/1` saves the story pages, and
  `test/visual/stories.spec.mjs` compares each one with its baseline at 1440 px and 390 px. The first caller of the job
  starts that run, and each later caller gets its result.

  Each test file that promises the story states calls `run/1` and then `assert_passed/1`, so a wrong picture fails each
  of them. These files stand in one part of `Conductor.E2eParts`, as each part is a job of its own.
  """

  import ExUnit.Assertions

  alias Conductor.BrowserAssets
  alias Conductor.E2eParts
  alias Conductor.OncePerRun
  alias Conductor.StoryPages

  @visual Path.expand("../visual", __DIR__)

  @type result :: %{output: String.t(), status: non_neg_integer(), tests: pos_integer()}

  @doc "The result of the pictures of this test run. The first call takes them with `take`."
  @spec run((-> result())) :: result()
  def run(take \\ &__MODULE__.take/0), do: OncePerRun.get({__MODULE__, take}, take)

  @doc "The test files that check the Storybook pictures: each one that asks for the shared run."
  @spec test_files() :: [Path.t()]
  def test_files do
    for file <- E2eParts.all_test_files(),
        File.read!(file) =~ ~r/StoryPictures\.run\(\)/,
        do: file
  end

  @doc """
  The saved story pages, with the stylesheet that they load (`Conductor.StoryPages.save/0`), as the index of that save.
  The first call of the job saves them. That save empties the folder first, so a test that adds a page of its own calls
  this function before it.
  """
  @spec pages() :: [map()]
  def pages do
    OncePerRun.get({__MODULE__, :pages}, fn ->
      BrowserAssets.stylesheet()
      StoryPages.save().pages
    end)
  end

  @doc "Saves the story pages, and compares the picture of each one with its baseline."
  @spec take() :: result()
  def take do
    [_page | _] = pages = pages()
    {output, status} = compare([])
    %{output: output, status: status, tests: StoryPages.tests(pages) * 2}
  end

  @doc """
  Runs `stories.spec.mjs` on the saved story pages at both widths, with more arguments of Playwright, such as
  `["--grep", " icon"]`, and more variables, such as `BASELINES`. Gives its output and its exit status.
  """
  @spec compare([String.t()], [{String.t(), String.t()}]) :: {String.t(), non_neg_integer()}
  def compare(args, env \\ []) do
    # Only stories.spec.mjs and its projects: another spec reads pages that its own test file saves.
    System.cmd(
      "npx",
      ["playwright", "test", "stories.spec.mjs", "--project=1440", "--project=390" | args],
      cd: @visual,
      env: env,
      stderr_to_stdout: true
    )
  end

  @doc "Fails unless each picture of `result` matched its baseline. The message names each story page that did not."
  @spec assert_passed(result()) :: :ok
  def assert_passed(%{output: output, status: status, tests: tests}) do
    assert status == 0, output
    assert output =~ "  #{tests} passed", output
    :ok
  end
end

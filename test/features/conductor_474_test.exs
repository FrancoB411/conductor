defmodule Conductor.Features.Conductor474Test do
  # dendral/conductor#474: a change to Conductor's decision core comes with its law. The scenarios build a repo in a
  # temporary folder: master holds the core files, and a branch changes one of them. They run the real step "A core
  # change has its law" of the job laws, with the base that the step "Code changed?" of that job read.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-474.feature"

  import Conductor.TestGit

  alias Conductor.PrQa

  @moduletag :tmp_dir

  @step "A core change has its law"
  @stops "lib/conductor/core/stops.ex"
  @picker "lib/conductor/core/command_picker.ex"
  @law "test/laws/command_picker_laws_test.exs"

  # Master holds the files; the branch changes each file of `changed`. The script reads its core list from its own
  # folder, so the repo holds a copy of scripts/.
  defp branch!(tmp, changed) do
    work = Path.join(tmp, "work")
    origin = Path.join(tmp, "origin.git")
    clone = Path.join(tmp, "clone")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])

    for path <- [@stops, @picker, @law] do
      File.mkdir_p!(Path.dirname(Path.join(work, path)))
      File.write!(Path.join(work, path), "# #{path}\n")
    end

    File.cp_r!("scripts", Path.join(work, "scripts"))
    commit!(work, "master")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    git!(tmp, ["clone", "--quiet", origin, clone])
    git!(clone, ["checkout", "--quiet", "-b", "engineer/1-change"])
    for path <- changed, do: File.write!(Path.join(clone, path), "# changed\n", [:append])
    commit!(clone, "branch")
    %{clone: clone}
  end

  defp run_step(%{clone: clone, tmp_dir: tmp}) do
    base = PrQa.code_changed!(clone, tmp, "laws")["base"]

    script =
      String.replace(
        PrQa.step!("laws", @step),
        ~r/.\{\{ steps\.changes\.outputs\.base \}\}/,
        base
      )

    PrQa.sh(script, cd: clone)
  end

  # Scenario: A core change with no law

  defgiven ~r/^a pull request that changes lib\/conductor\/core\/stops.ex and no file of test\/laws\/\z/,
           _,
           %{tmp_dir: tmp} do
    {:ok, branch!(tmp, [@stops])}
  end

  defwhen ~r/^CI runs\z/, _, state do
    {out, code} = run_step(state)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^the job laws fails and names the core file and "add or change a law"\z/, _, %{
    out: out,
    code: code
  } do
    assert code == 1, out
    assert out =~ @stops
    assert out =~ "add or change a law"
  end

  # Scenario: A core change with its law

  defgiven ~r/^a pull request that changes the CommandPicker and a law of test\/laws\/\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok, branch!(tmp, [@picker, @law])}
  end

  defthen ~r/^the job laws runs the laws and the Lean proofs, and passes when they hold\z/, _, %{
    out: out,
    code: code
  } do
    assert code == 0, out

    # The step runs before the laws: the job then runs the laws and their Lean proofs, and fails when one fails.
    names = "laws" |> PrQa.steps!() |> Enum.map(& &1["name"])
    assert Enum.find_index(names, &(&1 == @step)) < Enum.find_index(names, &(&1 == "The laws"))
    assert PrQa.step!("laws", "The laws") =~ "mix test --only laws"
  end

  # Scenario: Code Lynx cannot translate

  defgiven ~r/^a pull request whose core change Lynx cannot translate\z/, _, %{tmp_dir: tmp} do
    # The step cannot know what Lynx translates: a core change with no law file fails all the same.
    {:ok, branch!(tmp, [@picker])}
  end

  defthen ~r/^the property law is still required, and the PR text names the code with no proof\z/,
          _,
          %{
            out: out,
            code: code
          } do
    assert code == 1, out
    assert out =~ @picker
    assert out =~ "name in the pull request text each core change that Lynx cannot translate"
  end
end

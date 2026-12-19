defmodule Conductor.Laws do
  @moduledoc """
  Verifies the laws of the CommandPicker (conductor#64) and of the Stops (conductor#491) with Lynx and Lean, in one run
  of Lean, and names each law whose proof fails.

  The laws are in `Conductor.Laws.CommandPicker` and `Conductor.Laws.Stops`; the lemmas their proofs use are in the
  Lean modules `test/laws/support/lean/CommandPickerLemmas.lean` and `test/laws/support/lean/StopsLemmas.lean`. They
  compile only in the laws env, which has Lynx (ADR 0023). This
  module compiles in the test env too, so the feature test of conductor#64 compiles there, and calls Lynx and the laws
  only when a test tagged `:laws` runs. Each namespace of that module names the laws that rest on its
  lemmas, so a failed lemma names those laws. `broken/2` compiles a copy of the CommandPicker with one change, so a
  test can show that a broken law fails.

  Lynx needs Elan and the Lean of `lean-toolchain` on `PATH`: run `nix develop`, then
  `MIX_ENV=laws mix test --only laws --timeout 600000`.
  """

  # Its own top-level boundary: only the laws tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []

  # Lynx and the laws modules are in the laws env only.
  @compile {:no_warn_undefined, [Lynx.Laws, Conductor.Laws.CommandPicker, Conductor.Laws.Stops]}

  @picker_laws [
    :merge_only_in_review_at_head,
    :at_most_one_command_of_each_kind,
    :at_most_one_command_of_each_kind_per_repo,
    :move_carries_its_column,
    :later_follows_the_stage_order,
    :run_again_runs_the_fix
  ]

  @stops_laws [
    :no_stop_contradicts_a_finished_command,
    :unknown_fact_never_says_nothing_to_wait_on,
    :an_unread_card_keeps_its_open_stop,
    :an_unread_card_starts_no_stop_from_its_facts,
    :no_state_falls_to_no_reason,
    :a_background_job_is_no_persons_decision,
    :no_card_is_stopped_by_a_refusal_the_engineer_moved_past
  ]

  @laws @picker_laws ++ @stops_laws

  # The laws module of each law.
  @modules Map.new(@picker_laws, &{&1, Conductor.Laws.CommandPicker})
           |> Map.merge(Map.new(@stops_laws, &{&1, Conductor.Laws.Stops}))

  # The laws of each Lean module of lemmas, and the laws that rest on the lemmas of each namespace of it.
  @lemma_files %{
    "CommandPickerLemmas" =>
      {@picker_laws,
       %{
         "Common" => @picker_laws,
         "Picker" => @picker_laws,
         "MergeOnlyInReviewAtHead" => [:merge_only_in_review_at_head],
         "AtMostOneCommandOfEachKind" => [
           :at_most_one_command_of_each_kind,
           :at_most_one_command_of_each_kind_per_repo
         ],
         "MoveCarriesItsColumn" => [:move_carries_its_column],
         "LaterFollowsTheStageOrder" => [:later_follows_the_stage_order],
         "RunAgainRunsTheFix" => [:run_again_runs_the_fix]
       }},
    "StopsLemmas" =>
      {@stops_laws,
       %{
         "StopsCommon" => @stops_laws,
         "NoStopContradictsAFinishedCommand" => [:no_stop_contradicts_a_finished_command],
         "UnknownFactNeverSaysNothingToWaitOn" => [:unknown_fact_never_says_nothing_to_wait_on],
         "AnUnreadCardKeepsItsOpenStop" => [:an_unread_card_keeps_its_open_stop],
         "AnUnreadCardStartsNoStopFromItsFacts" => [:an_unread_card_starts_no_stop_from_its_facts],
         "NoStateFallsToNoReason" => [:no_state_falls_to_no_reason],
         "ABackgroundJobIsNoPersonsDecision" => [:a_background_job_is_no_persons_decision],
         "NoCardIsStoppedByARefusalTheEngineerMovedPast" => [
           :no_card_is_stopped_by_a_refusal_the_engineer_moved_past
         ]
       }}
  }

  @lemmas Path.expand("../laws/support/lean", __DIR__)
  @lib Path.expand("../../lib", __DIR__)
  @command_picker "conductor/core/command_picker.ex"

  @doc "The name of each law."
  @spec all() :: [atom()]
  def all, do: @laws

  @doc "Runs `law` as a function on `args`: true when the law holds for them; it raises when it does not."
  @spec holds?(atom(), [term()]) :: boolean()
  def holds?(law, args) when law in @laws, do: apply(Map.fetch!(@modules, law), law, args)

  @doc """
  The table of the law `run_again_runs_the_fix` (conductor#473): each Stage with the fix of a Check that stops a Card
  there.
  """
  @spec stops() :: [{atom(), atom()}]
  def stops do
    # The laws module compiles in the laws env only, so the call names it by a variable.
    laws = Conductor.Laws.CommandPicker
    laws.stops()
  end

  @doc """
  Verifies the laws against the CommandPicker and the Stops. Returns `:ok`, or `{:error, failed}`: each law whose
  proof fails, with Lean's messages.
  """
  @spec verify() :: :ok | {:error, %{atom() => [String.t()]}}
  def verify do
    [Conductor.Laws.CommandPicker, Conductor.Laws.Stops]
    |> Lynx.Laws.verify(postlude: @lemmas)
    |> failed()
    |> case do
      failed when failed == %{} -> :ok
      failed -> {:error, failed}
    end
  end

  # The script of the second VM of verify_broken/3: it compiles the broken copy, loads it from a BEAM file in place of
  # the module of the source, so Lynx reads that file, and prints the result of verify/0.
  @script ~S"""
  path = System.fetch_env!("CONDUCTOR_LAWS_BROKEN")
  Code.put_compiler_option(:ignore_module_conflict, true)
  [{module, beam}] = Code.compile_file(path)
  beam_path = Path.rootname(path) <> ".beam"
  File.write!(beam_path, beam)
  :code.purge(module)
  {:module, ^module} = :code.load_binary(module, String.to_charlist(beam_path), beam)
  IO.puts("LAWS:" <> Base.encode64(:erlang.term_to_binary(Conductor.Laws.verify())))
  """

  @doc """
  Verifies the laws against a copy of the CommandPicker, or of the module of the source `file` under `lib/`, in which
  `new` replaces `old`, which must occur once. A second VM (`mix run`) compiles and loads the copy, so the module of the
  tests stays as it is.
  """
  @spec verify_broken(String.t(), String.t(), String.t()) ::
          :ok | {:error, %{atom() => [String.t()]}}
  def verify_broken(old, new, file \\ @command_picker) do
    source = File.read!(Path.expand(file, @lib))
    [_before, _after] = String.split(source, old)
    dir = Path.join(System.tmp_dir!(), "conductor-laws-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    file = Path.join(dir, Path.basename(file))
    File.write!(file, String.replace(source, old, new))

    {output, _status} =
      System.cmd("mix", ["run", "--no-start", "--no-compile", "--no-deps-check", "-e", @script],
        env: [{"MIX_ENV", "laws"}, {"CONDUCTOR_LAWS_BROKEN", file}],
        stderr_to_stdout: true
      )

    File.rm_rf!(dir)

    case Regex.run(~r/^LAWS:(\S+)$/m, output) do
      [_line, result] -> result |> Base.decode64!() |> :erlang.binary_to_term()
      nil -> raise "the second VM gave no result:\n" <> output
    end
  end

  @doc "A text that names each law of `failed`, and the first Lean message of each."
  @spec message(%{atom() => [String.t()]}) :: String.t()
  def message(failed) do
    Enum.map_join(failed, "\n", fn {law, [first | _]} -> "law #{law} failed: #{first}" end)
  end

  # The laws that each failed report names. An error in the lemmas names the laws of the namespace that holds its
  # line; an error in a law's theorem names that law; any other error names every law. Lynx skips the laws when a
  # lemma fails, so a skipped report names no law.
  defp failed(reports) do
    for %{status: :error} = report <- reports,
        diagnostic <- errors(report),
        law <- laws(report.module, diagnostic),
        reduce: %{} do
      failed -> Map.update(failed, law, [diagnostic.message], &(&1 ++ [diagnostic.message]))
    end
  end

  defp errors(%{diagnostics: diagnostics} = report) do
    case Enum.filter(diagnostics, &(&1.severity == :error)) do
      [] -> [%{declaration: nil, message: "#{report.module} did not verify"}]
      errors -> errors
    end
  end

  defp laws(module, %{line: line}) when is_map_key(@lemma_files, module) do
    {all, namespaces} = Map.fetch!(@lemma_files, module)

    case Enum.take_while(namespaces(module), fn {start, _name} -> start <= line end) do
      [] -> all
      before -> Map.fetch!(namespaces, before |> List.last() |> elem(1))
    end
  end

  defp laws(_module, %{declaration: declaration}) when is_binary(declaration) do
    law =
      declaration
      |> String.split(".")
      |> List.last()
      |> String.trim("«")
      |> String.split("/")
      |> hd()

    if law in Enum.map(@laws, &Atom.to_string/1), do: [String.to_existing_atom(law)], else: @laws
  end

  defp laws(_module, _diagnostic), do: @laws

  # The line on which each namespace of the Lean module `module` of lemmas starts, in order.
  defp namespaces(module) do
    for {line, number} <-
          @lemmas
          |> Path.join(module <> ".lean")
          |> File.read!()
          |> String.split("\n")
          |> Enum.with_index(1),
        [_, name] <- [Regex.run(~r/^namespace (\w+)/, line)],
        do: {number, name}
  end
end

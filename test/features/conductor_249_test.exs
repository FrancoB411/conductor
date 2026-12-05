defmodule Conductor.Features.Conductor249Test do
  # dendral/conductor#249: a new Command is one new file. Each Command module declares its name and its params
  # (`use Conductor.Command`), and Conductor derives the list of names, the map of names to modules and the exports of
  # the Commands Boundary from the files of lib/conductor/commands/ when it compiles.
  # Scenarios 2 and 3 compile a fixture module and expect the compile to raise; scenario 4 runs a job of each Command
  # through ObanUniqueJob with the job args of today and compares the params with the params of before this Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: Mimic replaces each Command's run/2 for the test process, and scenario 2 compiles a module.
  use Cabbage.Feature, async: false, file: "conductor-249.feature"
  use Mimic

  alias Conductor.Core.CommandNames
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Scope

  # The shared files that a new Command edited before this Card.
  @shared_files [
    "lib/conductor/core/command_names.ex",
    "lib/conductor/runtime/command_modules.ex",
    "lib/conductor/commands_modules.ex",
    "lib/conductor/runtime/oban_unique_job.ex"
  ]

  # Scenario: A new Command edits no shared list

  defgiven ~r/^the Command modules in lib\/conductor\/commands\/\z/, _, _ do
    names =
      for file <- Path.wildcard("lib/conductor/commands/*.ex"), do: Path.basename(file, ".ex")

    assert length(names) == 13
    {:ok, %{names: names}}
  end

  defwhen ~r/^the architecture check reads the shared Command files\z/, _, %{names: names} do
    found =
      for file <- @shared_files,
          source = File.read!(file),
          name <- names,
          word <- [name, Macro.camelize(name)],
          Regex.match?(~r/\b#{word}\b/, source),
          do: "#{file}: #{word}"

    {:ok, %{found: found}}
  end

  defthen ~r/^no shared file names a Command name or a Command module by hand\z/, _, %{
    found: found
  } do
    assert found == [], "These shared files name a single Command:\n" <> Enum.join(found, "\n")
  end

  # Scenario: A Command module with no name fails the build

  defgiven ~r/^a Command module that does not declare its name\z/, _, _ do
    {:ok,
     %{
       source: """
       defmodule Conductor.Commands.Nameless249 do
         use Conductor.Command
       end
       """
     }}
  end

  # Scenario: A Command name with no module fails the build

  defgiven ~r/^the CommandPicker picks a Command name that no Command module declares\z/, _, _ do
    {:ok,
     %{
       source: """
       defmodule Conductor.Fixture249Picker do
         @no_such_command Conductor.Core.CommandNames.name!(:no_such_command)
       end
       """
     }}
  end

  defwhen ~r/^the Engineer compiles Conductor\z/, _, %{source: source} do
    error = assert_raise ArgumentError, fn -> Code.compile_string(source) end
    {:ok, %{message: Exception.message(error)}}
  end

  defthen ~r/^the build fails and names the module\z/, _, %{message: message} do
    assert message =~ "Conductor.Commands.Nameless249"
  end

  defthen ~r/^the build fails and names the Command name\z/, _, %{message: message} do
    assert message =~ ":no_such_command"
  end

  # Scenario: Each existing Command still runs

  defgiven ~r/^the 13 Commands of today\z/, _, _ do
    # Each job's args as the CommandPicker and the API keep them, and the params that ObanUniqueJob gave each Command
    # module before this Card.
    jobs = [
      {%{"command" => "start_engineer", "card" => "c#1", "fingerprint" => "c#1:start_engineer"},
       %{card: "c#1"}},
      {%{
         "command" => "merge_pull_request",
         "card" => "c#1",
         "fingerprint" => "abc",
         "head" => "abc"
       }, %{card: "c#1", head: "abc"}},
      {%{"command" => "tell_engineer", "card" => "c#1", "fingerprint" => "c0ffee1"},
       %{card: "c#1", commit: "c0ffee1"}},
      {%{"command" => "fresh_start", "card" => "c#1", "fingerprint" => "c#1:fresh-start:b"},
       %{card: "c#1"}},
      {%{
         "command" => "fresh_start",
         "card" => "c#1",
         "fingerprint" => "c#1:review-failed:abc",
         "review" => "abc"
       }, %{card: "c#1", review: "abc"}},
      {%{
         "command" => "move_card",
         "card" => "c#1",
         "fingerprint" => "c#1:review",
         "column" => "Review"
       }, %{card: "c#1", column: "Review"}},
      {%{
         "command" => "report_change",
         "card" => "c#1",
         "fingerprint" => "story:abc",
         "text" => "Changed."
       }, %{card: "c#1", text: "Changed."}},
      {%{
         "command" => "write_settings",
         "card" => "franco",
         "fingerprint" => "g-1",
         "lifted" => ["Bash"]
       }, %{account: "franco", lifted: ["Bash"]}},
      {%{
         "command" => "redraw_roadmap",
         "card" => "roadmap",
         "fingerprint" => "r1",
         "text" => "graph"
       }, %{card: "roadmap", text: "graph"}},
      {%{"command" => "stop_engineer", "card" => "c#1", "fingerprint" => "c#1:stop"},
       %{card: "c#1"}},
      {%{"command" => "review_code", "card" => "c#1", "fingerprint" => "abc", "head" => "abc"},
       %{card: "c#1", head: "abc"}},
      {%{
         "command" => "show_state",
         "card" => "c#1",
         "fingerprint" => "s1",
         "text" => "Now: CI",
         "ended" => false
       }, %{card: "c#1", label: "Now: CI", ended: false}},
      {%{
         "command" => "report_delay",
         "card" => "c#1",
         "fingerprint" => "d1",
         "text" => "A Delay."
       }, %{card: "c#1", text: "A Delay."}},
      {%{
         "command" => "post_checks",
         "card" => "c#1",
         "fingerprint" => "p1",
         "head" => "abc",
         "checks" => []
       }, %{card: "c#1", head: "abc", checks: []}}
    ]

    assert jobs |> Enum.map(&elem(&1, 0)["command"]) |> Enum.uniq() |> Enum.sort() ==
             CommandNames.all() |> Enum.map(&Atom.to_string/1) |> Enum.sort()

    {:ok, %{jobs: jobs}}
  end

  defwhen ~r/^the full test suite and the laws run\z/, _, %{jobs: jobs} do
    # The full suite and the laws job run in CI; here ObanUniqueJob runs each job once.
    ran =
      for {args, _params} <- jobs do
        name = String.to_existing_atom(args["command"])
        module = Module.concat(Conductor.Commands, Macro.camelize(args["command"]))

        expect(module, :run, fn %Scope{}, params ->
          send(self(), {:ran, name, params})
          :ok
        end)

        assert ObanUniqueJob.perform(%Oban.Job{args: args}) == :ok
        assert_received {:ran, ^name, params}
        params
      end

    {:ok, %{ran: ran}}
  end

  defthen ~r/^each test passes, and ObanUniqueJob runs each Command with the same params as before\z/,
          _,
          %{jobs: jobs, ran: ran} do
    assert ran == Enum.map(jobs, &elem(&1, 1))
  end
end

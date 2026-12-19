defmodule Conductor.CommandFilesTest do
  # Conductor.CommandFiles runs when a module compiles. These tests run it in the test process, so each part and each
  # failure of it runs once under the test's coverage too.
  use ExUnit.Case, async: true

  alias Conductor.CommandFiles.Source
  alias Conductor.Core.CommandNames
  alias Conductor.Runtime.CommandModules

  describe "use Conductor.CommandFiles" do
    test "gives the caller the names, modules, exports, off-Board Commands, Commands that move a Card, tools and inputs of lib/conductor/commands/" do
      [{module, _bytecode}] =
        Code.compile_string("""
        defmodule Conductor.CommandFilesTest.Caller do
          use Conductor.CommandFiles, [:names, :modules, :exports, :run_off_board, :moves_card, :tools, :inputs]

          def parts,
            do:
              {@command_names, @command_modules, @command_exports, @command_run_off_board, @command_moves_card,
               @command_tools, @command_inputs}
        end
        """)

      {names, modules, exports, run_off_board, moves_card, tools, inputs} = module.parts()

      assert names == CommandNames.all()
      assert Keyword.keys(modules) == names
      assert {:move_card, Conductor.Commands.MoveCard} in modules
      assert :MoveCard in exports
      assert run_off_board == [:stop_engineer]

      # The Commands that move a Card from one state to the next (conductor#492, conductor#525), in the order of their
      # file names: a report of a Delay or of a change, a note to the TechLead and the other Commands move no Card.
      assert moves_card ==
               ~w(fresh_start merge_pull_request move_card move_into_build notify_engineer put_in_draft
                  restart_engineer review_code start_engineer stop_engineer tell_engineer update_branch)a

      assert [card: _about] = tools[:put_in_draft][:args]

      # The input of each fix Command (conductor#574), and none for a Command that is no fix.
      assert inputs[:update_branch] == [:head, :master]
      assert inputs[:tell_engineer] == [:commit]
      refute Keyword.has_key?(inputs, :move_card)
      refute Keyword.has_key?(tools, :move_card)
      refute module.__mix_recompile__?()
    end
  end

  describe "Source.commands!/1" do
    @describetag :tmp_dir

    test "reads the name, the module and the use options of each file", %{tmp_dir: tmp} do
      file =
        write(tmp, "a.ex", """
        defmodule Conductor.Commands.A do
          use Conductor.Command, name: :a, run_off_board: true
        end
        """)

      assert [%{name: :a, module: [:Conductor, :Commands, :A], opts: opts}] =
               Source.commands!([file])

      assert opts[:run_off_board]
    end

    test "names the module that declares no Command name", %{tmp_dir: tmp} do
      file =
        write(tmp, "b.ex", "defmodule Conductor.Commands.B do\n  use Conductor.Command\nend\n")

      error = assert_raise ArgumentError, fn -> Source.commands!([file]) end
      assert Exception.message(error) =~ "Conductor.Commands.B"
    end

    test "names the file that holds no Command module", %{tmp_dir: tmp} do
      file = write(tmp, "c.ex", ":no_module\n")

      error = assert_raise ArgumentError, fn -> Source.commands!([file]) end
      assert Exception.message(error) =~ "c.ex holds no Command module"
    end

    test "names the Command name that two modules declare", %{tmp_dir: tmp} do
      files =
        for module <- ["D", "E"] do
          write(tmp, "#{module}.ex", """
          defmodule Conductor.Commands.#{module} do
            use Conductor.Command, name: :same
          end
          """)
        end

      error = assert_raise ArgumentError, fn -> Source.commands!(files) end
      assert Exception.message(error) =~ ":same"
    end
  end

  test "CommandModules names the Stop Command as the one Command that runs off the Board" do
    assert CommandModules.run_off_board() == ["stop_engineer"]
  end

  # conductor#574: ObanUniqueJob makes one `perform/1` clause for each name that CommandModules lists.
  test "CommandModules lists each Command name of CommandNames, for the perform clauses of ObanUniqueJob" do
    assert Enum.sort(CommandModules.names()) == Enum.sort(CommandNames.all())
  end

  defp write(dir, name, source) do
    path = Path.join(dir, name)
    File.write!(path, source)
    path
  end
end

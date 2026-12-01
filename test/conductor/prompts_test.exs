defmodule Conductor.PromptsTest do
  @moduledoc """
  Every prompt that Conductor sends is one file in priv/prompts/ (lib/conductor/prompts.ex;
  docs/decisions/0008-prompts-in-one-folder.md). These tests fail on a prompt file with a slot that the prompt module
  does not know (test/support/prompt_slots.ex), and on prompt text in a module of lib/ (test/support/prompt_text.ex).
  """

  # Not async: a test of fill/2 sets the prompt folder in the app's config (PromptSlots.with_folder/2).
  use ExUnit.Case, async: false

  alias Conductor.Prompts
  alias Conductor.PromptSlots
  alias Conductor.PromptText

  @moduletag :tmp_dir

  describe "the prompt files" do
    test "use only the slots that the prompt module knows" do
      assert PromptSlots.check() == :ok
    end

    test "a file with an unknown slot fails, with the file and the slot named", %{tmp_dir: tmp} do
      File.mkdir_p!(Path.join(tmp, "engineer"))
      File.write!(Path.join(tmp, "engineer/first.md"), "Card {{card}}, branch {{branch}}.\n")

      assert {:error, message} = PromptSlots.check(tmp)
      assert message =~ "engineer/first.md: slots that Conductor does not fill: {{branch}}"
    end
  end

  describe "fill/2" do
    test "gives the text of the file with each slot filled", %{tmp_dir: tmp} do
      File.mkdir_p!(Path.join(tmp, "engineer"))

      File.write!(
        Path.join(tmp, "engineer/first.md"),
        "You build {{card}}.\nThen {{card}} is done.\n"
      )

      assert PromptSlots.with_folder(tmp, fn ->
               Prompts.fill("engineer/first", card: "conductor#7")
             end) ==
               "You build conductor#7.\nThen conductor#7 is done."
    end

    test "fails when the caller gives no value for a slot of the file", %{tmp_dir: tmp} do
      File.write!(Path.join(tmp, "first.md"), "You build {{card}}.\n")

      assert_raise ArgumentError, ~r/first.md.*\{\{card\}\}/, fn ->
        PromptSlots.with_folder(tmp, fn -> Prompts.fill("first", []) end)
      end
    end

    test "refuses a file with a slot that the module does not know, and names each such slot", %{
      tmp_dir: tmp
    } do
      File.write!(
        Path.join(tmp, "first.md"),
        "{{card}} on {{branch}} in {{repo}} and {{branch}}.\n"
      )

      assert_raise ArgumentError,
                   "first.md: slots that Conductor does not fill: {{branch}}, {{repo}}",
                   fn ->
                     PromptSlots.with_folder(tmp, fn ->
                       Prompts.fill("first", card: "conductor#7")
                     end)
                   end
    end

    test "refuses a name that leaves the prompt folder", %{tmp_dir: tmp} do
      File.mkdir_p!(Path.join(tmp, "prompts"))
      File.write!(Path.join(tmp, "secret.md"), "a file outside the prompt folder\n")

      for name <- [
            "../x",
            "../secret",
            "/etc/passwd",
            "engineer/../../secret",
            "Engineer First",
            ""
          ] do
        assert_raise ArgumentError, ~r/not a prompt name/, fn ->
          PromptSlots.with_folder(Path.join(tmp, "prompts"), fn -> Prompts.fill(name, []) end)
        end
      end
    end

    test "the Engineer's first prompt names the Card" do
      assert Prompts.fill("engineer/first", card: "conductor#7", number: "7") =~
               "You are the Engineer of Card conductor#7."
    end
  end

  describe "prompt text in lib/" do
    test "no module of lib/ holds prompt text" do
      assert PromptText.check("lib", "priv/prompts") == :ok
    end

    test "a module that holds a sentence of a prompt fails, with the module named", %{
      tmp_dir: tmp
    } do
      write_module(tmp, """
      defmodule Conductor.Copied do
        def text, do: "Judge that work against the Card: keep what serves the Card"
      end
      """)

      assert {:error, message} = PromptText.check(tmp, "priv/prompts")
      assert message =~ "Conductor.Copied"
    end

    test "a module that sends its own sentence to claude or tmux send-keys fails", %{tmp_dir: tmp} do
      write_module(tmp, """
      defmodule Conductor.Sender do
        def start(card), do: ["claude", "--name", card, "Please build \#{card} now."]
        def nudge(card), do: ["send-keys", "-t", card, "Go on with the work.", "Enter"]
      end
      """)

      assert {:error, message} = PromptText.check(tmp, "priv/prompts")
      assert message =~ "Conductor.Sender"
    end

    test "a module that sends only flags and values to claude passes", %{tmp_dir: tmp} do
      write_module(tmp, """
      defmodule Conductor.Flags do
        def start(name, prompt), do: ["claude", "--name", name, "--remote-control", name, prompt]
      end
      """)

      assert PromptText.check(tmp, "priv/prompts") == :ok
    end
  end

  defp write_module(dir, source), do: File.write!(Path.join(dir, "module.ex"), source)
end

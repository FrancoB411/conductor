defmodule Conductor.Features.Conductor212Test do
  # Pending stubs of card 212: the Owner or the TechLead restarts one Card's Engineer, or swaps its model or its AI
  # Coding Tool, while the other Engineers keep running. The Card turns each stub into a Cabbage test first, then
  # builds until it passes (conductor#138). The reset of connections waits for the TechLead's design.
  use Conductor.PendingFeature, file: "conductor-212.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/212
  # Design: guides/architecture/modules.md#7-conductoradapters-libconductoradapters (line 105), the Engineer Adapter:
  # each AI Coding Tool is one module, and the Commands name no tool; ROADMAP.md lists the Commands under "Not placed
  # yet" with no guide section.
  # Build: lib/conductor/commands/restart_engineer.ex with options for the model and the tool, its name in
  # core/command_names.ex, the LetMe rule for the Owner and the TechLead, and a start with a given model in
  # lib/conductor/adapters/engineer.ex and engineer/claude_code.ex.
  # Prove: given two Cards in Build with running test Engineers, when the Owner sends the Command for the first Card
  # with another model, then the test Engineer records one restart of the first Card with that model and its first
  # prompt, and no call for the second Card; a model or tool that the config does not list refuses and names the
  # allowed values.
  # Capacity: none. Laws: none.
  @tag card: 212
  pending "The Owner swaps the model of one Engineer"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/212
  # Design: guides/architecture/card-lifecycle.md#the-end-of-an-engineer (line 260), step 4: the clone stays while it
  # holds work that is not pushed.
  # Build: the restart in the Engineer Adapter keeps the clone and starts the new session in it.
  # Prove: given a clone with an unpushed commit, when the TechLead restarts the Engineer, then the clone and the
  # commit stay and the new session starts in the same folder.
  # Capacity: none. Laws: none.
  @tag card: 212
  pending "A restart keeps unpushed work"
end

defmodule Storybook.Screen do
  # Each component that a page uses, one story page each, with all its states (conductor#248, conductor#396).
  use PhoenixStorybook.Index

  # Only the Storybook reads the stories, in dev and test; they call only the components of lib/conductor_web. Its own
  # boundary, with no check: the app's map (lib/conductor/boundaries.ex) holds the code of lib/.
  use Conductor.Boundaries.Declare, top_level?: true, check: [in: false, out: false]

  def folder_name, do: "Screen parts"
  def folder_open?, do: true
end

# Saves the story pages and the story states of the Storybook (designs/README.md, "Components"; conductor#248) into
# test/visual/out/stories/ (not in git), with Conductor.StoryPages. ../shoot.mjs and stories.spec.mjs then open them.
#
# Run from the repo root, after `mix tailwind conductor`: `MIX_ENV=test mix run test/visual/stories.exs`. The test env
# serves the Storybook through the endpoint, with no server and no work of Conductor's own.
:ok = Conductor.StoryPages.load_modules()
%{pages: pages, states: states} = Conductor.StoryPages.save()

IO.puts(
  "#{length(pages)} story pages and #{length(states)} story states in #{Conductor.StoryPages.out()}"
)

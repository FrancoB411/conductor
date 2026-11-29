# 0008: Every Prompt Lives in One Folder, One File for Each Prompt

**Date:** Sun 2026-11-29

**Status:** accepted. The Owner decided it in the TechLead chat.

## Context

The Owner edits the prompts that the sessions get. In the harness, the prompts are strings spread over Elixir modules and scripts, so each edit starts with a search. Conductor has one prompt today, the Engineer's first prompt, a string in `lib/conductor/adapters/engineer/claude_code.ex`. More prompts follow, the step back of conductor#33 first.

## Decision

1. **Every text that Conductor sends to a session lives in `priv/prompts/`.** The folder holds prompts and nothing else, so the Owner goes to one place to edit any of them.
2. **Each prompt is one file, named by who gets it and when,** for example `engineer/first.md`. A change to one prompt touches one file, so two Cards that change two prompts never edit the same file. No index file lists the prompts.
3. **A prompt is plain Markdown with named slots,** such as `{{card}}`. One module fills the slots. A slot that the module does not know fails the tests.
4. **A prompt points to AGENTS.md for how to work and write.** It does not copy those rules, so they stay in one place.
5. **A test fails when prompt text is in `lib/`.**

## Consequences

- The Owner edits a prompt in one file, through master like any change.
- A new prompt is a new file and the code that sends it; no shared file grows.
- The Card that builds this moves the first prompt out of `claude_code.ex` and comes before conductor#33, so conductor#33 changes only files in `priv/prompts/`.

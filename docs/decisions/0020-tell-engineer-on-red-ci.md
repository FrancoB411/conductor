# 0020: Conductor Tells the Engineer Once When CI Ends Red

**Date:** Tue 2026-12-01

**Status:** accepted. The Owner gave the design in the TechLead chat, and the TechLead wrote conductor#66.

## Context

`CIGreen` gave Fail for every CI state but `success`, and it had no fix Command. When CI ended red on a first commit,
the Engineer ended its turn, and nothing woke it. On Tue 2026-12-01 conductor#56 and conductor#43 each waited about
3 hours on a red CI, until the TechLead told each Engineer by hand. The Owner's rule: everything that stops a Card is a
bug, and Conductor helps a stopped Card move.

## Decision

1. **A new CheckStep `CIEnded` comes before `CIGreen`** in BuildToReview. It passes on `success`, `failure` and
   `error`, and fails on every other state: no result, `pending`, or a state that Gitea may add. Its fix is nil, so
   Conductor waits while CI runs. The Owner chose a pass-fail CheckStep over a CI state with three values in
   `CIGreen`: the Walk stops at the first failing CheckStep, so a push makes Conductor wait again with no extra rule.
2. **`CIGreen` gets the fix `:tell_engineer`.** The fingerprint is the newest commit, as for each fix other than the
   start, so ObanUniqueJob runs one TellEngineer for each red commit.
3. **The CommandPicker picks TellEngineer only while fewer than two commits failed.** From the second red commit, the
   Fresh Start of ADR 0015 replaces it, so the Engineer never gets both for one Event.
4. **The TellEngineer Command is a copy of the FreshStart path:** the Authorizer (Owner and system only), a running
   Engineer or a retry, and a new Engineer Adapter callback `tell/2`.
5. **ClaudeCode types only the prompt and Enter.** It types no Escape and no `/clear`, so the Engineer keeps its
   session, and a busy Engineer reads the prompt after its turn. The prompt is `priv/prompts/engineer/ci_red.md`. It
   names the red commit, and tells the Engineer to skip it when it pushed a newer commit already, because no Command
   reads the GitHost (Boundary rule 4).

## Consequences

- A Card with a red CI waits at most one Engineer turn.
- The first scenario of conductor#33 changes: CI that fails once now sends the prompt of a red CI, and still no Fresh
  Start.
- The combined CI state counts every commit status of the commit. A status that no Engineer can fix also turns the CI
  red. Conductor posts no status today; conductor#54 must keep its statuses out of this state, or name them.
- The prompt holds no log of the failed check. The Engineer reads the checks of the pull request itself.

# A Turn That Ends on an API Error Is a Stop of the TechLead

**Date:** Thu 2026-12-24

**Status:** accepted. The TechLead named the options and the pick in
[card 746: The TechLead's list names a Card whose Engineer stopped on an API error, instead of a Card that stays "Working"](https://git.dendral.net/dendral/conductor/issues/746),
and the Owner moved the Card into Build.

## Context

Claude Code ends a turn with the hook `StopFailure`, and sends no `Stop`, when its API fails. Conductor acted on that
hook only for a lost login. After each other error the Engineer stayed "Working": its Card had no Stop, and each notice
to it waited for an end of the turn that never came.

No one had seen the hook of a rate limit. The Engineer ran Claude Code 2.1.316 against a local stub of the API. The
answer 429 gave the error `rate_limit`, and the answer 500 gave `server_error`.

## Decision

1. **A `StopFailure` of any error ends the turn.** The Engineer is idle, and its text names the error.
2. **A Card in Build with such an Engineer gets the Stop `tech-lead-decision`**, from the time of the hook. A lost login
   keeps its own Stop, `logged-out`.
3. **Conductor may type into that session, but the turn answered no Comment.** Only a `Stop` answers a Comment, so no
   merge goes ahead of one.
4. **A later `StopFailure` of another error clears a lost login.** The API took the login, so the login works.

Rejected alternatives:

- **A new Cause `api-error`.** It needs a budget, words, a pill and laws, and the same person acts.
- **Conductor types "go on" by itself.** A rate limit would stop each try, and each try costs tokens.
- **A time limit for "Working".** A long turn is normal, so the limit gives false alarms.

## Consequences

- The next prompt of anyone ends the Stop. A notice of Conductor is such a prompt.
- An Engineer that was stuck on a refusal of the guard shows the API error, not the refusal.
- A Card in Review gets no Stop from the error: its merge does not need the Engineer.

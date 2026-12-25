# Once Irreversible, the Owner Approves the Merge

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead named the options and the pick in
[card 759: Conductor asks the Owner before it merges a Card that ever had the Irreversible label, instead of merging it when a session takes the label off](https://git.dendral.net/dendral/conductor/issues/759),
and the Owner moved the Card into Build. It extends
[The Owner Approves an Irreversible Merge by Grant](20261221064136-the-owner-approves-an-irreversible-merge-by-grant.md).

## Context

The Check `Reversible` read only the newest labels of a Card. All sessions share one account of the Git host, and that
account can take a label off. The tool policy refuses the plain forms of that command, but a text rule stops no session
that hides it. So a session could take `change/irreversible` off, and Conductor then merged the Card with no word of
the Owner. No case is known.

Gitea writes one `label` item in the timeline of a Card for each add and each removal of a label. Conductor reads that
timeline already, for the pull request and the moves of the Card.

## Decision

1. **A Card that ever had the label merges only on the Owner's grant line `merge <repo>#<n>`.** The label counts when
   the Card has it now, had it at its approval, or has it in its history. An add and a removal both count.
2. **The rule names no account.** It holds when all sessions, the TechLead and Conductor share one account.
3. **Conductor's own comments count as history too.** Gitea gives an old `label` item the name that the label has
   today. So after a rename, only the approval comment and the comment of a label change still name the label.

## Alternatives

- **Ignore a removal by the account of the sessions.** Rejected: it needs a list of accounts. It cannot tell the
  TechLead that spends a grant of the Owner from a rogue Engineer.
- **Put the label back.** Rejected: two writers fight over one label, and a merge can fall between two reads.

## Consequences

- No change of a label lowers the approval that a merge needs. The law `OnceIrreversibleTheOwnerApproves` tests it.
- A Card that got the label by mistake costs the Owner one line. The grant `remove Irreversible from <repo>#<n>` still
  takes the label off, but the merge still needs the line `merge <repo>#<n>`.
- Conductor makes no new call to the Git host.
- Conductor does not count a label that an account renamed before Conductor first read the Card in Build: no answer of
  Gitea holds the old name.

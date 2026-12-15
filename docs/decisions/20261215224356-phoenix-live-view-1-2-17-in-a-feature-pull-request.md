# phoenix_live_view 1.2.17 Rides in the Pull Request of conductor#470

**Status:** accepted. The TechLead of conductor#470 decided it, after the code review of that pull request failed the
bump as an unrelated change. The Owner checks it at the pull request review.

## Context

Two advisories name `phoenix_live_view` 1.2.16, the version in the `mix.lock` of `master`:
[EEF-CVE-2026-147458](https://osv.dev/vulnerability/EEF-CVE-2026-147458) and
[EEF-CVE-2026-144882](https://osv.dev/vulnerability/EEF-CVE-2026-144882). So `mix hex.audit` fails the Code Scan
check of each pull request. Run 21151 shows it: the Code Scan of commit 84e4edf8 failed at "Hex advisory audit", and
that commit has the same `mix.lock` as `master` (51d38b43). No pull request can merge while that check is red.

## Decision

1. **The pull request of conductor#470 bumps `phoenix_live_view` from 1.2.16 to 1.2.17.** OSV gives 1.2.17 as the
   first fixed patch of the 1.2 line for both advisories. The pin `~> 1.2` in `mix.exs` stays.
2. **The bump changes two files only.** `mix.lock` changes one line. The HEEx formatter of 1.2.17 joins one line of
   `lib/conductor_web/controllers/page_html/home.html.heex`; the text of the page stays the same.
3. **The bump is a commit of its own,** and the pull request text names it as the fix of the red `master` check.

Rejected alternatives:

- **A separate pull request for the bump first.** It needs its own Card and its own CI and review rounds, and
  conductor#470 stays blocked until it merges. The bump is one line of `mix.lock`.
- **Wait for a newer `master`.** No other Card fixes the advisories, so the check stays red for every pull request.

## Consequences

- `mix hex.audit` finds no advisory, and the Code Scan check of the pull request passes.
- A reader of the diff of conductor#470 sees `mix.lock` and `home.html.heex` change. This record says why.

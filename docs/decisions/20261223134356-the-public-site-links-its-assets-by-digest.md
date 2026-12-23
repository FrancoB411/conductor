# The Public Site Links Its Style Sheets and Scripts by the Digest of Their Content

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked this option in
[card 712: The public site gives each changed style sheet and script a new address, so a returning visitor's browser loads it at once instead of the old copy for four hours](https://git.dendral.net/dendral/conductor/issues/712).
The Owner approved the Card with the move into Build.

## Context

The landing page linked `/assets/css/app.css`, the same address after each release. The live site lets a browser keep
that file for four hours. On 2026-12-22 a browser opened the page before a release and again after it. The browser
showed the new text with the old style sheet, and the header covered a heading.

## Decision

`mix site.build` runs `mix phx.digest` on the folder of the site, and the landing page links the digested addresses. A
changed file has a new address, and an unchanged file keeps its address. The task builds the style sheet and the scripts
in the folder of the site, not in `priv/static/assets`, so no other build of the app changes a release of the site.

## Alternatives

- **`no-cache` in `site/nginx.conf`.** Rejected: nginx asks for one hour and the live header says four, so nginx alone
  does not decide it. Each visit would also ask again for each file.
- **Clear Cloudflare's cache at each release.** Rejected: it does not reach the copy in a visitor's browser.

## Consequences

- The browser of a returning visitor loads each changed file at once, and uses its own copy of each other file.
- The site also holds each file at its plain address, so a page that a browser still holds from before this change works.
- The Docs of the site keep the addresses that ExDoc gives them.

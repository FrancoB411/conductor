# Visual Baselines Come From the Nix-Pinned Browser

**Status:** accepted. The Owner asked for it on Wed 2026-12-09, in
[card 406: The Engineer makes the visual baselines on its own machine with the same pinned browser and fonts as CI, and no picture goes into a CI log](https://git.dendral.net/dendral/conductor/issues/406):
"File pinned browser". It changes item 3 of [0012](0012-workstation-home-with-nix.md): the tools of the flake gain
Node, Chromium and fonts.

## Context

The visual test lets no pixel change between a baseline and its run. CI downloaded its own Chromium into a plain
container, so only CI could make a baseline that CI accepts. CI printed each new picture into its log as base64, and the
Engineer could not read it back: three times on Wed 2026-12-09 the Owner served the log from the laptop.

CI runs on the workstation, so the same Nix store paths give the same Chromium, Skia and fonts on both.

## Decision

1. **The devShell of `flake.nix` pins the browser and the fonts of the visual test.** It adds Node, the Chromium of
   nixpkgs' `playwright-driver`, three font packages and one `fonts.conf` that lists only them. Playwright reads the
   browser from `PLAYWRIGHT_BROWSERS_PATH`, and fontconfig reads `FONTCONFIG_FILE`.
2. **The npm version follows nixpkgs.** nixpkgs carries one `playwright-driver` at a time, and the flake shares its
   nixpkgs pin with dendral-platform. So `test/visual/package.json` pins `@playwright/test` at
   `playwright-driver.version`, and a test fails when they differ.
3. **One way to draw.** The config sets one device pixel for each CSS pixel, no font hinting and no GPU.
4. **The Engineer makes the baselines; CI only compares.** `make baselines` writes each missing or changed picture
   in the devShell. CI runs the end-to-end step with the browser and the fonts of the devShell, and its own Elixir.
5. **No picture goes into a log.** A failed picture is one log line that names its baseline and the pixels that differ.
   CI keeps the pictures of a failed run as the artifact `visual-pictures`.

Rejected: Playwright's Docker image. Each Card has its own Linux user (conductor#107), and Docker access for each of
those users equals root, so it undoes that isolation.

## Consequences

- A nixpkgs update that changes `playwright-driver` needs a Card that moves the npm pin and makes the baselines again.
- CI installs Nix in the job test, as in the job laws. Both jobs keep the store of the devShell as a binary cache, keyed
  on `flake.nix` and `flake.lock`.
- The devShell of `make start` also holds the browser, so the first start after this change downloads it once.

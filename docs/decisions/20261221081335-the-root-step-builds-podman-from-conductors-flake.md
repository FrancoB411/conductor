# The Root Step Builds Podman From Conductor's Own Flake

**Status:** accepted. The Owner moved
[card 653: Conductor's root setup builds Podman from Conductor's own flake and pins it, instead of looking for a Podman on the PATH that only Dendral-Platform's devShell gives](https://git.dendral.net/dendral/conductor/issues/653)
into Build.

## Context

The root step pins the Podman that each Engineer's containers run with, in `session-tools.conf`. It took that Podman
from `PODMAN` or from the PATH. Only Dendral-Platform's devShell puts Podman on the PATH. On 2026-12-21, after a
reboot, the Owner ran the one-time setup from a plain root shell. It found no Podman, warned and went on, so no
Engineer could start. No garbage-collection root kept the store path that the Owner then typed by hand.

## Decision

1. **Conductor's flake gives Podman.** `flake.nix` has the output `packages.x86_64-linux.podman`, from the nixpkgs of
   `flake.lock`.
2. **Root builds it from the root copy.** The one-time setup copies `flake.nix` and `flake.lock` into the root copy.
   It builds Podman from that root-owned flake into the out-link `/usr/local/lib/conductor/podman`. The out-link is a
   garbage-collection root. The setup pins the store path behind it.
3. **A failed build stops.** The setup stops with an error and writes no sudo rule, helper or command.
4. **The root step builds a lost Podman again.** At each start, the root step checks that the pinned path exists. When
   it does not, the root step builds it again, or the start fails.

## Alternatives

- **Install Podman in the system profile.** Rejected: a second source of Podman that drifts from `flake.lock`, and a
  step that Conductor does not own.
- **Keep the PATH lookup, and fail instead of warning.** Rejected: it still needs Dendral-Platform's devShell.

## Consequences

- Each machine pins the Podman of `flake.lock`. A new `flake.lock` brings its Podman at the next one-time setup.
- A `nix-collect-garbage` does not delete the pinned Podman.
- The one-time setup and a start with a lost Podman need Nix and its binary cache.

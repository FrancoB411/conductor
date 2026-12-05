defmodule Conductor.Features.Conductor107Test do
  # Pending stubs of card 107: each Card's Engineer runs as its own Linux user, so no Engineer can read or forge
  # another Card's token. The three scenarios pass on the real workstation too, not only in tests. The Card turns each
  # stub into a Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-107.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/107
  # Design: guides/architecture/security-and-policy.md#3-engineer-isolation-and-tokens (line 47), "One Linux user for
  # each Card".
  # Build: the Engineer Adapter creates the user card-<repo>-<n> through the Shell Adapter (the Card user helper of
  # lib/conductor/adapters/shell.ex) and runs the AI Coding Tool as it; each token file of Conductor.Tokens belongs to
  # its Card's user with mode 0600; remove the shortcut tags of card 97 that name this Card.
  # Prove: given the Engineers of Card A and Card B (two users on the workstation, or a stand-in file owner in the
  # test), when the Engineer of Card A reads the token file of Card B, then the read fails with permission denied.
  # Capacity: Conductor removes the Linux user, its home and its clone when it stops the Engineer. Laws: none.
  @tag card: 107
  pending "An Engineer cannot read another Card's token"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/107
  # Design: guides/architecture/security-and-policy.md#3-engineer-isolation-and-tokens (line 52), "The Linux user and
  # the token must agree"; guides/architecture/security-and-policy.md#2-authentication-and-authorization (line 35):
  # the Authenticator finds the account from the kernel.
  # Build: the Authenticator of lib/conductor/inputs/api/authenticator/ reads the Linux user of the local connection
  # and refuses a token whose Card differs from the user's Card.
  # Prove: given the Engineer of Card A sends a Query with the token of Card B, when the Authenticator checks it, then
  # the API answers 401 and records nothing for Card B.
  # Capacity: none. Laws: none.
  @tag card: 107
  pending "The kernel proof names the Card"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/107
  # Design: guides/architecture/security-and-policy.md#3-engineer-isolation-and-tokens (line 49), "A secret in memory
  # signs every token": no file holds it.
  # Build: the signing secret lives in the memory of the working copy only (made at a start by hand, handed to the new
  # copy by a Deploy); the dev config's committed secret goes.
  # Prove: given an Engineer, when it searches its files, the config and the release for the secret, then it finds
  # none it can read.
  # Capacity: none. Laws: none.
  @tag card: 107
  pending "No Engineer can sign a token"
end

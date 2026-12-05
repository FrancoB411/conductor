defmodule Conductor.Features.Conductor115Test do
  # Pending stubs of card 115: Conductor reads all its settings from its own .env, named in .env.example, so anyone
  # can run it with no Dendral setup; the third scenario is the README part of the release (the TechLead's comment of
  # 2026-12-05). The Card turns each stub into a Cabbage test first, then builds until it passes (conductor#138,
  # conductor#246).
  use Conductor.PendingFeature, file: "conductor-115.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/115
  # Design: guides/architecture/modules.md#4-conductorconfig-libconductorconfig (line 50): config is the only path
  # through which settings enter lib/ (line 138).
  # Build: config/runtime.exs reads CONDUCTOR_OWNER with System.fetch_env!, with no default; the Owner's account goes
  # from config/config.exs, config/test.exs and test/conductor/scope_test.exs (a placeholder Owner in tests).
  # Prove: given an environment with no CONDUCTOR_OWNER, when config/runtime.exs is read (Config.Reader with the env
  # unset), then it raises and the error names CONDUCTOR_OWNER; git grep finds no Owner account in the repo.
  # Capacity: none. Laws: none.
  @tag card: 115
  pending "No Owner is set"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/115
  # Design: guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback (line 70), "The start
  # command starts no second copy": make start builds and starts Blue with the same steps as a Deploy.
  # Build: .env.example names every setting the code reads (config/prod-env.names is the list); scripts/start.sh and
  # lib/conductor/start.ex load Conductor's own .env, not ~/.config/dendral/session.env; config/runtime.exs drops the
  # harness token fallbacks; an ADR changes ADR 0009 item 6; remove the shortcut tag [sc-035fb29a] in both files.
  # Prove: given a .env from .env.example and no harness file or harness token names, when the start reads its
  # settings, then Conductor starts and its Board read uses the .env values; .env.example and the code agree.
  # Capacity: none. Laws: none.
  @tag card: 115
  pending "A fresh start from .env"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/115
  # Design: guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback (line 70) is the nearest
  # section (make start); the one-command README start is new design that the Owner approved on 2026-12-05 (the
  # TechLead's comment on the Card, section 5 of the working-effectiveness audit).
  # Build: README.md names git, Nix, the .env from .env.example and one command that starts Conductor; the start gets
  # its tools from the flake (flake.nix), not from the tools on PATH.
  # Prove: given a fresh container with only git and Nix and a recorded Git host (a stand-in Gitea), when the test runs
  # the README's command, then Conductor reads the Board within ten minutes; a scan of README.md finds no Dendral host,
  # no Owner name and no harness file.
  # Capacity: none. Laws: none.
  @tag card: 115
  pending "A stranger runs Conductor from the README in under ten minutes"
end

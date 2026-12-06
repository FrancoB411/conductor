# Same targets in every app repo. CI runs `mix coveralls.cobertura` directly.
# `start` is Conductor's own: it starts or restarts Conductor in the tmux session conductor (scripts/start.sh).
# `boot-off` and `boot-on` turn the start at boot off and on (mix conductor.boot, conductor#293), in the devShell of this
# copy, as start.sh runs mix.
.PHONY: test precommit start boot-off boot-on
NIX_DEVELOP = nix --extra-experimental-features 'nix-command flakes' develop --command
test:
	mix test
precommit:
	mix precommit
start:
	scripts/start.sh
boot-off:
	$(NIX_DEVELOP) mix conductor.boot off
boot-on:
	$(NIX_DEVELOP) mix conductor.boot on

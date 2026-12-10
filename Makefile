# Same targets in every app repo. CI runs `mix test.partitions --cover` directly.
# `start` is Conductor's own: it starts or restarts Conductor in the tmux session conductor (scripts/start.sh).
# `boot-off` and `boot-on` turn the start at boot off and on (mix conductor.boot, conductor#293), in the devShell of this
# copy, as start.sh runs mix. `status` names the copy that works, its port and its commit (mix conductor.status,
# conductor#132).
# `baselines` writes each missing or changed picture of the visual test in the browser and the fonts of flake.nix, which
# CI uses too (conductor#406): look at each changed picture in test/visual/baselines/ before you commit it.
.PHONY: test precommit start boot-off boot-on status baselines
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
status:
	$(NIX_DEVELOP) mix conductor.status
baselines:
	$(NIX_DEVELOP) sh -c 'cd test/visual && npm ci && cd ../.. && UPDATE_BASELINES=1 mix test --only e2e'

# Same targets in every app repo. CI runs `mix test.partitions --cover` directly.
# `start`, `stop` and `status` are Conductor's own: each runs the command conductor (scripts/conductor, conductor#622),
# which the one-time setup installs as /usr/local/bin/conductor. It starts, stops or reads the unit conductor of systemd.
# `baselines` writes each missing or changed picture of the visual test in the browser and the fonts of flake.nix, which
# CI uses too (conductor#406): look at each changed picture in test/visual/baselines/ before you commit it.
.PHONY: test precommit start stop status baselines
NIX_DEVELOP = nix --extra-experimental-features 'nix-command flakes' develop --command
test:
	mix test
precommit:
	mix precommit
start:
	conductor start
stop:
	conductor stop
status:
	conductor status
baselines:
	$(NIX_DEVELOP) sh -c 'cd test/visual && npm ci && cd ../.. && UPDATE_BASELINES=1 mix test --only e2e'

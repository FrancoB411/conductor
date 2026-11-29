# Same targets in every app repo. CI runs `mix coveralls.cobertura` directly.
# `start` is Conductor's own: it starts or restarts Conductor in the tmux session conductor (scripts/start.sh).
.PHONY: test precommit start
test:
	mix test
precommit:
	mix precommit
start:
	scripts/start.sh

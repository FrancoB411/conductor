# Same targets in every app repo. CI runs `mix coveralls.cobertura` directly.
.PHONY: test precommit
test:
	mix test
precommit:
	mix precommit

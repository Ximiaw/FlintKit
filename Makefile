LUA ?= lua5.1
LUAC ?= luac5.1
EXAMPLE := dist/mdst_workshop

.PHONY: check syntax test lint example smoke

check: syntax lint test smoke

syntax:
	find scripts examples tests -name '*.lua' -print0 | xargs -0 -n 1 $(LUAC) -p

test:
	$(LUA) tests/run.lua

lint:
	luacheck scripts examples tests

example:
	mkdir -p $(EXAMPLE)
	cp -R examples/workshop/. $(EXAMPLE)/
	cp -R scripts/mdst scripts/mdst.lua $(EXAMPLE)/scripts/
	cp LICENSE $(EXAMPLE)/

smoke: example
	MDST_EXAMPLE=$(EXAMPLE) $(LUA) tests/run.lua example

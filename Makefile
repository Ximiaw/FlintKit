LUA ?= lua5.1
LUAC ?= luac5.1
EXAMPLE := dist/mdst_workshop
RELICS := dist/fk_relics
TRAINING := dist/fk_training
EXPEDITION := dist/fk_expedition

.PHONY: check syntax test lint example relics training expedition smoke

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

relics:
	mkdir -p $(RELICS)
	cp -R examples/relics/. $(RELICS)/
	cp -R scripts/mdst scripts/mdst.lua $(RELICS)/scripts/
	cp LICENSE $(RELICS)/

training:
	mkdir -p $(TRAINING)
	cp -R examples/training/. $(TRAINING)/
	cp -R scripts/mdst scripts/mdst.lua $(TRAINING)/scripts/
	cp LICENSE $(TRAINING)/

expedition:
	mkdir -p $(EXPEDITION)
	cp -R examples/expedition/. $(EXPEDITION)/
	cp -R scripts/mdst scripts/mdst.lua $(EXPEDITION)/scripts/
	cp LICENSE $(EXPEDITION)/

smoke: example relics training expedition
	MDST_EXAMPLE=$(EXAMPLE) $(LUA) tests/run.lua example
	MDST_EXAMPLE=$(RELICS) $(LUA) tests/run.lua relics
	MDST_EXAMPLE=$(TRAINING) $(LUA) tests/run.lua training
	MDST_EXAMPLE=$(EXPEDITION) $(LUA) tests/run.lua worldgen expedition

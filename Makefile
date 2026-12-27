LUA ?= lua5.1
LUAC ?= luac5.1
EXAMPLE := dist/mdst_workshop
RELICS := dist/fk_relics
ARCHIVE := dist/fk_archive_trial
TRAINING := dist/fk_training
EXPEDITION := dist/fk_expedition
BEACON := dist/fk_beacon
AUTOMATION := dist/fk_automation

.PHONY: check syntax test lint example relics archive training expedition beacon automation smoke smoke-style

check: syntax lint test smoke test-tools hints

syntax:
	find scripts examples tests tools -name '*.lua' -print0 | xargs -0 -n 1 $(LUAC) -p

test:
	$(LUA) tests/run.lua

lint:
	luacheck scripts examples tests tools/*.lua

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

archive:
	mkdir -p $(ARCHIVE)/scripts/fk_relics
	cp -R examples/archive/. $(ARCHIVE)/
	cp -R examples/relics/scripts/fk_relics/boss.lua examples/relics/scripts/fk_relics/boss $(ARCHIVE)/scripts/fk_relics/
	cp -R scripts/mdst scripts/mdst.lua $(ARCHIVE)/scripts/
	cp LICENSE $(ARCHIVE)/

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

smoke: example relics archive training expedition beacon automation vigil
	$(MAKE) smoke-style STYLE=table
	$(MAKE) smoke-style STYLE=chain

smoke-style: STYLE ?= table
smoke-style: export MDST_API_STYLE = $(STYLE)
smoke-style:
	MDST_EXAMPLE=$(EXAMPLE) $(LUA) tests/run.lua example
	MDST_EXAMPLE=$(RELICS) $(LUA) tests/run.lua relics
	MDST_EXAMPLE=$(ARCHIVE) $(LUA) tests/run.lua archive chain relic_boss
	MDST_EXAMPLE=$(TRAINING) $(LUA) tests/run.lua training
	MDST_EXAMPLE=$(EXPEDITION) $(LUA) tests/run.lua worldgen expedition
	MDST_EXAMPLE=$(BEACON) $(LUA) tests/run.lua beacon
	MDST_EXAMPLE=$(AUTOMATION) $(LUA) tests/run.lua automation
	MDST_EXAMPLE=dist/fk_vigil $(LUA) tests/run.lua vigil

beacon:
	mkdir -p $(BEACON)
	cp -R examples/beacon/. $(BEACON)/
	cp -R scripts/mdst scripts/mdst.lua $(BEACON)/scripts/
	cp LICENSE $(BEACON)/

.PHONY: release test-tools
release:
	python3 -B tools/flint.py release --luac $(LUAC)

test-tools: release
	python3 -B -m unittest discover -s tests -p 'test_*.py'
	LUA=$(LUA) LUAC=$(LUAC) python3 -B tests/cli.py

.PHONY: hints
KIT ?= mdst
hints:
	mkdir -p dist/luals
	$(LUA) tools/hints.lua "$(KIT)"

automation:
	mkdir -p $(AUTOMATION)
	cp -R examples/automation/. $(AUTOMATION)/
	cp -R scripts/mdst scripts/mdst.lua $(AUTOMATION)/scripts/
	cp LICENSE $(AUTOMATION)/

.PHONY: vigil
vigil:
	mkdir -p dist/fk_vigil
	cp -R examples/vigil/. dist/fk_vigil/
	cp -R scripts/mdst scripts/mdst.lua dist/fk_vigil/scripts/
	cp LICENSE dist/fk_vigil/

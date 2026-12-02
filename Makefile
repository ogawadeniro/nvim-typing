.PHONY: test test-unit test-smoke test-keys

test: test-unit test-smoke test-keys

test-unit:
	nvim --headless -l tests/run.lua

test-smoke:
	nvim --headless -u NONE --cmd "set rtp+=." -l tests/smoke.lua

test-keys:
	nvim --headless -u NONE --cmd "set rtp+=." -l tests/keys.lua

.PHONY: test test-unit test-smoke test-keys run

test: test-unit test-smoke test-keys

# ローカルのコードを優先して起動する（開発用）
run:
	nvim --cmd "set rtp^=$(CURDIR)"

test-unit:
	nvim --headless -l tests/run.lua

test-smoke:
	nvim --headless -u NONE --cmd "set rtp+=." -l tests/smoke.lua

test-keys:
	nvim --headless -u NONE --cmd "set rtp+=." -l tests/keys.lua

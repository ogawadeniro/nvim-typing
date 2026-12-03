-- キーマップ経由でゲームが動くかの確認
-- nvim --headless -u NONE --cmd "set rtp+=." -l tests/keys.lua
local function assert_ok(cond, msg)
    if not cond then
        error("keys test failed: " .. msg, 2)
    end
end

-- 履歴は一時ファイルに逃がして実データを汚さないようにする
local cfg = require("nvim-typing.config").setup({ history_path = vim.fn.tempname() .. ".json" })
local game = require("nvim-typing.game").start(cfg, "command")
assert_ok(game.state == "menu", "menu")

-- スペースで待機画面へ、もう一度スペースで開始
vim.api.nvim_feedkeys(" ", "x", false)
vim.wait(200, function()
    return game.state == "ready"
end)
assert_ok(game.state == "ready", "space goes to ready")

vim.api.nvim_feedkeys(" ", "x", false)
vim.wait(200, function()
    return game.state == "playing"
end)
assert_ok(game.state == "playing", "space starts game")

-- 最初の1文字をマップ経由で打つ
local first = game.guide:sub(1, 1)
vim.api.nvim_feedkeys(first, "x", false)
vim.wait(200, function()
    return game.session.correct >= 1
end)
assert_ok(game.session.correct >= 1, "keymap feeds key: " .. first)

-- Esc でメニューへ
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "x", false)
vim.wait(200, function()
    return game.state == "menu"
end)
assert_ok(game.state == "menu", "esc returns to menu")

-- ゲーム記録を開いて Tab でグラフを切り替える（キーマップ経由）
local j = 0
while game.menu[game.selected].kind ~= "history" and j < #game.menu do
    vim.api.nvim_feedkeys("j", "x", false)
    vim.wait(50)
    j = j + 1
end
assert_ok(game.menu[game.selected].kind == "history", "history menu reachable")

vim.api.nvim_feedkeys(" ", "x", false)
vim.wait(200, function()
    return game.state == "history"
end)
assert_ok(game.state == "history", "space opens history")

-- Tab でタイプ → 指標 → グラフのフォーカスが回る
local before_metric = game.history_metric
assert_ok(game.graph_focus == "graph", "graph focused first")

vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Tab>", true, false, true), "x", false)
vim.wait(200, function()
    return game.graph_focus == "type"
end)
assert_ok(game.graph_focus == "type", "tab focuses type")

vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Tab>", true, false, true), "x", false)
vim.wait(200, function()
    return game.graph_focus == "metric"
end)
assert_ok(game.graph_focus == "metric", "tab focuses metric")

-- 指標にフォーカス中に l で CPM ⇔ 打鍵数を切り替える
vim.api.nvim_feedkeys("l", "x", false)
vim.wait(200, function()
    return game.history_metric ~= before_metric
end)
assert_ok(game.history_metric == "correct", "l toggles graph metric while focused")

-- タイプにフォーカスを移して l でタイプを切り替える
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Tab>", true, false, true), "x", false)
assert_ok(game.graph_focus == "graph", "tab returns to graph")
vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Tab>", true, false, true), "x", false)
assert_ok(game.graph_focus == "type", "tab focuses type again")
vim.api.nvim_feedkeys("l", "x", false)
vim.wait(200, function()
    return game.graph_type ~= "all"
end)
assert_ok(game.graph_type ~= "all", "l changes type while focused")

game:close()
print("keys test: ok")

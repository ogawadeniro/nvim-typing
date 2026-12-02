-- キーマップ経由でゲームが動くかの確認
-- nvim --headless -u NONE --cmd "set rtp+=." -l tests/keys.lua
local function assert_ok(cond, msg)
    if not cond then
        error("keys test failed: " .. msg, 2)
    end
end

local game = require("nvim-typing.game").start(require("nvim-typing.config").get(), "command")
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

game:close()
print("keys test: ok")

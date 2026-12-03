-- ゲーム用のキー入力。
-- 専用バッファに printable ASCII をバッファローカルで割り当てるよ。
-- （insertモードに入らず、normalモードの単キーマップだけで完結させる）
local M = {}

local CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"

local function lhs_for(c)
    if c == " " then
        return "<Space>"
    end
    if c == "<" then
        return "<lt>"
    end
    return c
end

function M.attach(buf, on_key)
    local opts = { buffer = buf, nowait = true, silent = true, noremap = true }

    for c in CHARS:gmatch(".") do
        vim.keymap.set("n", lhs_for(c), function()
            on_key(c)
        end, opts)
    end

    -- 状態に応じてゲーム側が解釈する特殊キー
    vim.keymap.set("n", "<CR>", function()
        on_key("\r")
    end, opts)
    vim.keymap.set("n", "<Esc>", function()
        on_key("<Esc>")
    end, opts)
    vim.keymap.set("n", "<C-c>", function()
        on_key("<C-c>")
    end, opts)

    -- 履歴・結果画面のグラフ操作用
    vim.keymap.set("n", "<Tab>", function()
        on_key("<Tab>")
    end, opts)
    vim.keymap.set("n", "<Left>", function()
        on_key("<Left>")
    end, opts)
    vim.keymap.set("n", "<Right>", function()
        on_key("<Right>")
    end, opts)
end

return M

-- ヘッドレスでの動作確認: nvim --headless -u NONE --cmd "set rtp+=." -l tests/smoke.lua
local function assert_ok(cond, msg)
    if not cond then
        error("smoke test failed: " .. msg, 2)
    end
end

local cfg = require("nvim-typing.config").setup({ time_limit = 60 })
local UI = require("nvim-typing.ui")

-- 選択行ハイライトが付いている行のテキストを返す
local function highlighted_line(game)
    local marks = vim.api.nvim_buf_get_extmarks(game.ui.buf, UI.ns, 0, -1, { details = true })
    for _, m in ipairs(marks) do
        if m[4] and m[4].line_hl_group == "NvimTypingSelected" then
            return vim.api.nvim_buf_get_lines(game.ui.buf, m[2], m[2] + 1, false)[1]
        end
    end
    return nil
end

-- 日本語モードで開始
local game = require("nvim-typing.game").start(cfg, "japanese")
assert_ok(game ~= nil, "game start")
assert_ok(game.state == "menu", "menu state")
assert_ok(game.selected == 2, "japanese selected")
assert_ok(
    (highlighted_line(game) or ""):find("日本語", 1, true) ~= nil,
    "menu highlight matches selection: " .. tostring(highlighted_line(game))
)

game:on_key(" ")
assert_ok(game.state == "ready", "ready state")
game:on_key(" ")
assert_ok(game.state == "playing", "playing state")
assert_ok(game.current ~= nil, "prompt loaded")
assert_ok(game.matcher ~= nil, "matcher loaded")

-- ガイド（代表表記）をなぞって何問かクリアする
local guard = 0
while game.session.correct < 40 and guard < 100 do
    guard = guard + 1
    local guide = game.guide
    for _, c in ipairs(require("nvim-typing.romaji.segment")._split_chars(guide)) do
        game:on_key(c)
        if game.state ~= "playing" then
            break
        end
    end
end

assert_ok(game.session.correct >= 40, "correct keys: " .. game.session.correct)
assert_ok(game.session.miss == 0, "no miss: " .. game.session.miss)
assert_ok(game.bonus_total >= 3, "bonus applied: " .. game.bonus_total)

-- ミスも記録される
local before = game.session.miss
game:on_key("!")
assert_ok(game.session.miss == before + 1, "miss counted")

-- 結果画面へ
game:finish()
assert_ok(game.state == "result", "result state")
assert_ok(game.stats.correct >= 40, "stats correct")
assert_ok(game.stats.accuracy > 0, "stats accuracy")

-- もう一度 → プレイ中、Esc → メニュー
game:on_key(" ")
assert_ok(game.state == "playing", "restart")
game:on_key("<Esc>")
assert_ok(game.state == "menu", "back to menu")

-- 英語モードに切り替えて開始
game:on_key("k")
game:on_key(" ")
assert_ok(game.state == "ready", "english ready")
game:on_key(" ")
assert_ok(game.set.id == "english", "english set: " .. tostring(game.set and game.set.id))
local guide = game.guide
for _, c in ipairs(require("nvim-typing.romaji.segment")._split_chars(guide)) do
    game:on_key(c)
end
assert_ok(game.session.correct > 0, "english correct")

game:close()
assert_ok(game.closed == true, "closed")

-- ローマ字ガイドの打鍵済みprefixが色分けされるか（別ゲームで確認）
local g2 = require("nvim-typing.game").start(cfg, "japanese")
g2:on_key(" ")
g2:on_key(" ")
assert_ok(g2.state == "playing", "guide check game playing")

local first_key = g2.guide:sub(1, 1)
g2:on_key(first_key)

local guide_row
local buf_lines = vim.api.nvim_buf_get_lines(g2.ui.buf, 0, -1, false)
for i, line in ipairs(buf_lines) do
    if line == "  " .. g2.guide then
        guide_row = i - 1
    end
end
assert_ok(guide_row ~= nil, "guide line found")

local typed_ok = false
local marks = vim.api.nvim_buf_get_extmarks(g2.ui.buf, UI.ns, { guide_row, 0 }, { guide_row, -1 }, { details = true })
for _, m in ipairs(marks) do
    local d = m[4] or {}
    if d.hl_group == "NvimTypingDone" and m[3] == 2 and (d.end_col or 0) >= 3 then
        typed_ok = true
    end
end
assert_ok(typed_ok, "typed prefix highlighted on guide")
g2:close()

-- 入力に応じてガイドの表記が動的に切り替わるか
local Segment = require("nvim-typing.romaji.segment")
local Matcher = require("nvim-typing.romaji.matcher")

local function has_line(g, text)
    for _, line in ipairs(vim.api.nvim_buf_get_lines(g.ui.buf, 0, -1, false)) do
        if line == text then
            return true
        end
    end
    return false
end

-- ゲームを開いて、指定した読みのお題を強制セットする
local function new_prompt_game(reading)
    local g = require("nvim-typing.game").start(cfg, "japanese")
    g:on_key(" ")
    g:on_key(" ")
    g.current = Segment.build(reading, "kana")
    g.matcher = Matcher.new(g.current.segments)
    g:render_play()
    return g
end

-- じゅ: ju → zyu → jyu
local g3 = new_prompt_game("じゅ")
assert_ok(has_line(g3, "  ju"), "initial guide is ju")
g3:on_key("z")
assert_ok(has_line(g3, "  zyu"), "guide switches to zyu after z")
g3:on_key("y")
assert_ok(has_line(g3, "  zyu"), "guide keeps zyu while typing zy")
g3:on_key("u")
assert_ok(g3.session.correct == 3, "zyu completes")
g3:close()

-- 完了したセグメントも「実際に打った表記」で表示されるか
-- 例: あした... の「し」を si で打ったら asitamo... になる
local g4 = new_prompt_game({ display = "明日も晴れるといいな", reading = "あしたもはれるといいな" })
assert_ok(has_line(g4, "  ashitamoharerutoiina"), "initial guide is ashita...")
g4:on_key("a")
g4:on_key("s")
g4:on_key("i")
assert_ok(has_line(g4, "  asitamoharerutoiina"), "guide shows si after し completion")
g4:close()

-- ん: xn / nn / n を打った通りに表示する
local g5 = new_prompt_game("んあ")
assert_ok(has_line(g5, "  nna"), "initial んあ guide is nna")
g5:on_key("x")
g5:on_key("n")
assert_ok(has_line(g5, "  xna"), "ん shows xn")
g5:close()

local g6 = new_prompt_game("んあ")
g6:on_key("n")
g6:on_key("n")
assert_ok(has_line(g6, "  nna"), "ん shows nn before vowel")
g6:close()

-- 子音の前の ん は n 単体でも通るので、nn を打つと表示が伸びる
local g7 = new_prompt_game("んか")
assert_ok(has_line(g7, "  nka"), "initial んか guide is nka")
g7:on_key("n")
assert_ok(has_line(g7, "  nka"), "ん shows n before consonant")
g7:on_key("n")
assert_ok(has_line(g7, "  nnka"), "ん shows nn before consonant")
g7:close()

-- 連続成功ボーナスまでのプログレスバー
local g8 = new_prompt_game("ああああああ")
assert_ok(has_line(g8, "  ボーナス [░░░░░░░░░░░░░░░░] 0/10  +1s"), "bonus bar starts at 0/10")
g8:on_key("a")
g8:on_key("a")
g8:on_key("a")
assert_ok(has_line(g8, "  ボーナス [█████░░░░░░░░░░░] 3/10  +1s"), "bonus bar fills with combo")
g8.session.bonus_combo = 29
g8:render_play()
assert_ok(has_line(g8, "  ボーナス [██████████████░░] 9/10  +3s"), "bonus bar near final bonus")
g8:on_key("a")
assert_ok(g8.session.bonus_combo == 0, "bonus counter resets after final bonus")
assert_ok(g8.session.combo == 4, "combo keeps growing")
assert_ok(has_line(g8, "  ボーナス [░░░░░░░░░░░░░░░░] 0/10  +1s"), "bonus bar restarts at 0/10")
g8:close()

-- ミスでお題の文字が赤くフラッシュする
local g9 = new_prompt_game("あ")
assert_ok(g9.ui.flashing ~= true, "not flashing initially")
g9:on_key("z")
assert_ok(g9.session.miss == 1, "miss counted")
assert_ok(g9.ui.flashing == true, "flash starts on miss")
assert_ok(
    vim.wo[g9.ui.win].winhl == "NormalFloat:NormalFloat",
    "window background is not changed"
)

-- お題の行に赤文字のextmarkが付いているか
local function has_flash(game)
    for _, row in ipairs(game.ui.prompt_rows or {}) do
        local marks = vim.api.nvim_buf_get_extmarks(game.ui.buf, UI.ns, { row, 0 }, { row, -1 }, { details = true })
        for _, m in ipairs(marks) do
            local d = m[4] or {}
            if d.hl_group == "NvimTypingMissFlash" then
                return true
            end
        end
    end
    return false
end

assert_ok(has_flash(g9), "prompt text flashes red")
vim.wait(400)
assert_ok(g9.ui.flashing == false, "flash ends")
assert_ok(has_flash(g9) == false, "flash mark removed")
assert_ok(
    vim.wo[g9.ui.win].winhl == "NormalFloat:NormalFloat",
    "window background unchanged after flash"
)
g9:close()

-- runtimepath に同じプラグインが二重に入ってもお題セットが重複しない
local cwd = vim.fn.getcwd()
vim.opt.rtp:append(cwd)
local deduped = require("nvim-typing.sets").load(cfg)
vim.opt.rtp:remove(cwd)
assert_ok(#deduped == 3, "sets deduplicated by id (got " .. #deduped .. ")")

print("smoke test: ok")

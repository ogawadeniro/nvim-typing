-- ヘッドレスでの動作確認: nvim --headless -u NONE --cmd "set rtp+=." -l tests/smoke.lua
local function assert_ok(cond, msg)
    if not cond then
        error("smoke test failed: " .. msg, 2)
    end
end

local history_path = vim.fn.tempname() .. ".json"
-- ボーナスの検証は間隔に依存するので、テスト内で明示しておく
local cfg = require("nvim-typing.config").setup({
    time_limit = 60,
    history_path = history_path,
    bonus = { { 10, 1 }, { 20, 2 }, { 30, 3 } },
})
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

-- 最下行のヘルプ行テキストと、背景ハイライトが付いているかを返す
local function bottom_help(game)
    local row = game.ui.height - 1
    local line = vim.api.nvim_buf_get_lines(game.ui.buf, row, row + 1, false)[1] or ""
    local has_bg = false
    for _, m in ipairs(
        vim.api.nvim_buf_get_extmarks(game.ui.buf, UI.ns, { row, 0 }, { row, -1 }, { details = true })
    ) do
        if m[4] and m[4].line_hl_group == "NvimTypingHelp" then
            has_bg = true
        end
    end
    return line, has_bg
end

-- 日本語モードで開始
local game = require("nvim-typing.game").start(cfg, "japanese")
assert_ok(game ~= nil, "game start")
local window_height = game.ui.height
assert_ok(window_height >= 17, "window tall enough: " .. window_height)
assert_ok(game.state == "menu", "menu state")
assert_ok(game.selected == 2, "japanese selected")
assert_ok(
    (highlighted_line(game) or ""):find("日本語", 1, true) ~= nil,
    "menu highlight matches selection: " .. tostring(highlighted_line(game))
)

local menu_help, menu_help_bg = bottom_help(game)
assert_ok(menu_help:find("j/k", 1, true) ~= nil, "menu help is at the bottom")
assert_ok(menu_help_bg, "menu help has background")

game:on_key(" ")
assert_ok(game.state == "ready", "ready state")
local ready_help, ready_help_bg = bottom_help(game)
assert_ok(ready_help:find("スタート", 1, true) ~= nil, "ready help is at the bottom")
assert_ok(ready_help_bg, "ready help has background")

game:on_key(" ")
assert_ok(game.state == "playing", "playing state")
assert_ok(game.current ~= nil, "prompt loaded")
assert_ok(game.matcher ~= nil, "matcher loaded")
local play_help, play_help_bg = bottom_help(game)
assert_ok(play_help:find("やめる", 1, true) ~= nil, "play help is at the bottom")
assert_ok(play_help_bg, "play help has background")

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

-- バッファに部分一致する行があるか
local function has_text(g, text)
    for _, line in ipairs(vim.api.nvim_buf_get_lines(g.ui.buf, 0, -1, false)) do
        if line:find(text, 1, true) then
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

-- ゲーム終了時に履歴が保存されている
local History = require("nvim-typing.history")
local saved = History.load(cfg)
assert_ok(#saved >= 1, "history saved on finish")
assert_ok(saved[#saved].label == "日本語", "saved label: " .. tostring(saved[#saved].label))

-- 比較用の記録を2件追加しておく（グラフの移動確認用）
History.append({
    at = os.time() - 3600,
    label = "テストA",
    correct = 10,
    miss = 0,
    accuracy = 100,
    cpm = 11,
    max_combo = 5,
}, cfg)
History.append({
    at = os.time() - 1800,
    label = "テストB",
    correct = 20,
    miss = 1,
    accuracy = 95,
    cpm = 22,
    max_combo = 8,
}, cfg)

-- メニューからゲーム記録を開ける
local g10 = require("nvim-typing.game").start(cfg)
for _ = 1, #g10.menu - 1 do
    g10:on_key("j")
end
assert_ok(g10.menu[g10.selected].kind == "history", "history menu selected")
g10:on_key(" ")
assert_ok(g10.state == "history", "history screen opened")
assert_ok(has_line(g10, "  タイプ: [すべて]   [CPM]  打鍵数"), "type and cpm metric shown")
local hist_help, hist_help_bg = bottom_help(g10)
assert_ok(hist_help:find("フォーカス", 1, true) ~= nil, "history help is at the bottom")
assert_ok(hist_help_bg, "history help has background")
assert_ok(g10.graph_selected == nil, "latest record selected by default")
assert_ok(g10.graph_focus == "graph", "graph focused by default")
assert_ok(g10.ui.height == window_height, "history window height matches menu")
assert_ok(#g10.ui.graph_rows == 3, "history graph has 3 rows")
assert_ok(
    g10.ui.graph_rows[1] == g10.ui.graph_selector_row + 2,
    "history graph has a blank line above it"
)

-- 実カーソルがグラフ行に置かれていない
local cursor_row = vim.api.nvim_win_get_cursor(g10.ui.win)[1] - 1
for _, row in ipairs(g10.ui.graph_rows) do
    assert_ok(cursor_row ~= row, "cursor not on graph row")
end
assert_ok(has_text(g10, "↑"), "graph has selection arrow")

-- 最新の記録の詳細が出ている
assert_ok(has_line(g10, "  CPM 22  正解 20  ミス 1  正確率 95.0%  最大コンボ 8"), "latest detail")

-- h / ← で1つ前の記録へ移動し、詳細が切り替わる
local function arrow_col(g)
    for i, line in ipairs(vim.api.nvim_buf_get_lines(g.ui.buf, 0, -1, false)) do
        local s = line:find("↑", 1, true)
        if s then
            return i - 1, s - 1
        end
    end
end

local before_row, before_col = arrow_col(g10)
g10:on_key("h")
assert_ok(g10.graph_selected == 2, "h moves selection")
assert_ok(has_line(g10, "  CPM 11  正解 10  ミス 0  正確率 100.0%  最大コンボ 5"), "detail follows selection")
assert_ok(has_text(g10, "テストA  1回前"), "previous record detail")
local after_row, after_col = arrow_col(g10)
assert_ok(after_row == before_row, "arrow stays on same row")
assert_ok(after_col == before_col - 1, "arrow moves left with selection")
g10:on_key("<Right>")
assert_ok(g10.graph_selected == 3, "right arrow moves back")

-- Tab でフォーカスが タイプ → 表示指標 → グラフ と回る
g10:on_key("<Tab>")
assert_ok(g10.graph_focus == "type", "tab focuses type")
g10:on_key("<Tab>")
assert_ok(g10.graph_focus == "metric", "tab focuses metric")

-- 指標にフォーカス中に h/l で打鍵数グラフに切り替わる（選択位置は維持）
g10:on_key("l")
assert_ok(has_line(g10, "  タイプ: [すべて]    CPM  [打鍵数]"), "correct metric shown")
assert_ok(g10.graph_selected == 3, "selection kept across toggle")

g10:on_key("<Tab>")
assert_ok(g10.graph_focus == "graph", "tab returns to graph")
g10:on_key("<Tab>")
assert_ok(g10.graph_focus == "type", "tab cycles back to type")

-- タイプにフォーカス中に h/l でタイプを切り替えられる
-- 英語の記録はまだないので「記録なし」になるよ
g10:on_key("l")
assert_ok(g10.graph_type == "english", "type switched to english: " .. tostring(g10.graph_type))
assert_ok(has_line(g10, "  まだ記録がないよ。1回遊んでみてね"), "empty type graph")

-- すべてに戻すと全件のグラフに戻る
g10:on_key("h")
assert_ok(g10.graph_type == "all", "type switched back to all")
assert_ok(has_line(g10, "  ゲーム記録（直近3回）"), "all records shown again")

-- 選択中のグラフ文字が強調されている
local current_mark = false
for _, m in ipairs(
    vim.api.nvim_buf_get_extmarks(g10.ui.buf, UI.ns, 0, -1, { details = true })
) do
    if m[4] and m[4].hl_group == "NvimTypingCurrent" then
        current_mark = true
    end
end
assert_ok(current_mark, "selected graph char highlighted")

g10:on_key("<Esc>")
assert_ok(g10.state == "menu", "esc returns to menu from history")
g10:close()

-- 結果画面にもグラフとカーソル移動がある
local g11 = require("nvim-typing.game").start(cfg, "japanese")
g11:on_key(" ")
g11:on_key(" ")
g11:finish()
assert_ok(g11.state == "result", "result after finish")
assert_ok(
    has_line(g11, "  [Tab] フォーカス  [h/l] 変更  [Space] もう一度  [Esc] メニュー"),
    "result screen has graph controls"
)
local result_help, result_help_bg = bottom_help(g11)
assert_ok(result_help:find("もう一度", 1, true) ~= nil, "result help is at the bottom")
assert_ok(result_help_bg, "result help has background")
assert_ok(g11.graph_type == "japanese", "result shows played type")
assert_ok(has_line(g11, "  タイプ: [日本語]   [CPM]  打鍵数"), "result type label")
assert_ok(g11.ui.height == window_height, "result window height matches menu")
assert_ok(#g11.ui.graph_rows == 3, "result graph has 3 rows")
assert_ok(
    g11.ui.graph_rows[1] == g11.ui.graph_selector_row + 2,
    "result graph has a blank line above it"
)
local result_cursor = vim.api.nvim_win_get_cursor(g11.ui.win)[1] - 1
for _, row in ipairs(g11.ui.graph_rows) do
    assert_ok(result_cursor ~= row, "cursor not on result graph row")
end
local _, jp_records = g11:graph_view(g11.result_history)
assert_ok(g11.graph_selected == nil, "result defaults to latest record")
g11:on_key("h")
assert_ok(g11.graph_selected == math.max(1, #jp_records - 1), "h moves selection on result")
g11:close()

-- runtimepath に同じプラグインが二重に入ってもお題セットが重複しない
local cwd = vim.fn.getcwd()
vim.opt.rtp:append(cwd)
local deduped = require("nvim-typing.sets").load(cfg)
vim.opt.rtp:remove(cwd)
assert_ok(#deduped == 3, "sets deduplicated by id (got " .. #deduped .. ")")

print("smoke test: ok")

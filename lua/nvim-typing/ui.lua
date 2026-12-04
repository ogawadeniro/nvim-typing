-- フローティングウィンドウの描画
local Graph = require("nvim-typing.graph")

local M = {}
M.__index = M

local ns = vim.api.nvim_create_namespace("nvim-typing")
-- テストからextmarkを確認できるように公開
M.ns = ns

local function setup_highlights()
    local function hl(name, opts)
        opts.default = true
        vim.api.nvim_set_hl(0, name, opts)
    end
    hl("NvimTypingDone", { link = "DiagnosticOk" })
    hl("NvimTypingCurrent", { bold = true, underline = true })
    hl("NvimTypingPending", { link = "Comment" })
    hl("NvimTypingDisplay", { link = "Title" })
    hl("NvimTypingHeader", { link = "Special" })
    hl("NvimTypingSelected", { link = "Visual" })
    hl("NvimTypingHint", { link = "Comment" })
    hl("NvimTypingTitle", { link = "Title" })
    -- 画面最下部のヘルプ行（背景色付き）
    hl("NvimTypingHelp", { link = "CursorLine" })
    -- ミス時にお題の背景を赤くフラッシュさせる
    hl("NvimTypingMissFlash", { bg = "#a02020", ctermbg = 124 })
end

-- グラフの縦の行数（1行8段階 × 3行 = 24段階）
local GRAPH_ROWS = 3
-- 3行グラフ＋2行の選択行＋詳細＋操作説明が収まる最小の高さ
-- 結果画面がいちばん高くて19行になるよ
local MIN_HEIGHT = 19
-- グラフ画面では実カーソルを先頭の空白行へ退避する（0始まり）
local CURSOR_PARK_ROW = 0

-- ボーナス進捗バーの幅（表示文字数）
local BAR_WIDTH = 16
-- バー1文字あたりのバイト数（extmarkの列計算に使う）
local BAR_CHAR_BYTES = #"█"

-- 次のボーナスまでのプログレスバーを組み立てる
-- 返り値: 行テキスト, バー開始バイト位置, 塗りつぶしバイト数, バー全体バイト数
-- ボーナス設定が無い/打ち止め前で表示不要なら nil
local function bonus_bar(state)
    local prefix = "  ボーナス ["
    if not state.bonus then
        return nil
    end

    local ratio = state.bonus.value / math.max(1, state.bonus.span)
    local suffix = string.format("] %d/%d  +%ds", state.bonus.value, state.bonus.span, state.bonus.bonus)

    local filled = math.floor(ratio * BAR_WIDTH + 0.5)
    local fill = string.rep("█", filled)
    local rest = string.rep("░", BAR_WIDTH - filled)
    return prefix .. fill .. rest .. suffix, #prefix, #fill, BAR_WIDTH * BAR_CHAR_BYTES
end

-- 残り時間・スコアのヘッダ
local function header(state)
    return string.format(
        "  残り %5.1fs   正解 %4d   コンボ %3d   ミス %3d",
        (state.remaining or 0) / 1000,
        state.correct or 0,
        state.combo or 0,
        state.miss or 0
    )
end

-- partials のうち variant のprefixになっている最長のものを返す
local function longest_prefix(variant, partials)
    local best = nil
    for _, p in ipairs(partials or {}) do
        if #p > 0 and #p <= #variant and variant:sub(1, #p) == p then
            if not best or #p > #best then
                best = p
            end
        end
    end
    return best
end

-- ヘルプ行をウィンドウの本当の最下行に置く（足りない分は空行で埋める）
local function append_help(lines, height, text)
    while #lines < height - 1 do
        lines[#lines + 1] = ""
    end
    lines[#lines + 1] = text
    return #lines - 1
end

function M.new(cfg)
    setup_highlights()
    return setmetatable({
        cfg = cfg,
        width = math.max(40, cfg.window.width),
        height = math.max(10, cfg.window.height, MIN_HEIGHT),
        buf = nil,
        win = nil,
    }, M)
end

function M:valid()
    return self.buf
        and vim.api.nvim_buf_is_valid(self.buf)
        and self.win
        and vim.api.nvim_win_is_valid(self.win)
end

function M:open()
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].swapfile = false
    vim.bo[buf].filetype = "nvim-typing"

    local row = math.max(0, math.floor((vim.o.lines - self.height) / 2) - 1)
    local col = math.max(0, math.floor((vim.o.columns - self.width) / 2))

    local win = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        width = self.width,
        height = self.height,
        row = row,
        col = col,
        style = "minimal",
        border = self.cfg.window.border,
        title = " nvim-typing ",
        title_pos = "center",
    })

    self.buf, self.win = buf, win
    vim.wo[win].wrap = false
    vim.wo[win].cursorline = false
    vim.wo[win].spell = false
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
    vim.wo[win].foldcolumn = "0"
    vim.wo[win].winhl = "NormalFloat:NormalFloat"
end

-- バッファ内容を差し替える（高さに足りない分は空行で埋める）
function M:_set(lines)
    if not self:valid() then
        return
    end
    while #lines < self.height do
        lines[#lines + 1] = ""
    end
    vim.bo[self.buf].modifiable = true
    vim.api.nvim_buf_set_lines(self.buf, 0, -1, false, lines)
    vim.bo[self.buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(self.buf, ns, 0, -1)
end

function M:_line_hl(row, group)
    vim.api.nvim_buf_set_extmark(self.buf, ns, row, 0, { line_hl_group = group })
end

function M:_mark(row, start_col, end_col, group, priority)
    if start_col >= end_col then
        return
    end
    vim.api.nvim_buf_set_extmark(self.buf, ns, row, start_col, {
        end_col = end_col,
        hl_group = group,
        priority = priority,
    })
end

-- グラフ画面では実カーソルがグラフに重ならないよう、先頭の空白行へ退避する
function M:_park_cursor()
    if self:valid() then
        pcall(vim.api.nvim_win_set_cursor, self.win, { CURSOR_PARK_ROW + 1, 0 })
    end
end

-- ミス時にお題の背景を赤くフラッシュさせる
function M:flash_miss()
    if not self:valid() then
        return
    end
    -- 連続ミス時は前のフラッシュを打ち切ってから始める
    self:_clear_flash()
    self.flashing = true

    -- お題の各行を覆うように赤背景のextmarkを重ねる
    -- extmarkのデフォルト優先度(4096)より高くして、進捗の色分けより手前に表示する
    for _, row in ipairs(self.prompt_rows or {}) do
        local line = vim.api.nvim_buf_get_lines(self.buf, row, row + 1, false)[1] or ""
        self:_mark(row, 0, #line, "NvimTypingMissFlash", 5000)
    end

    local ms = self.cfg.miss_flash_ms or 120
    self.flash_timer = vim.defer_fn(function()
        self.flash_timer = nil
        self.flashing = false
        -- 赤背景を消すため、最後の状態で描き直す
        if self.last_state and self:valid() then
            self:render_play(self.last_state)
        end
    end, ms)
end

-- フラッシュ状態を解除する（タイマーを止める）
function M:_clear_flash()
    self.flashing = false
    if self.flash_timer then
        pcall(function()
            self.flash_timer:stop()
            self.flash_timer:close()
        end)
        self.flash_timer = nil
    end
end

-- グラフの指標ごとの表示名と、記録から取り出すフィールド
local METRICS = {
    cpm = { label = "CPM", field = "cpm" },
    correct = { label = "打鍵数", field = "correct" },
}

-- 表示指標の並び順（CPM → 打鍵数）
local METRIC_ORDER = { "cpm", "correct" }

-- 記録から指標の値だけを取り出す
local function values_for(records, metric)
    local field = (METRICS[metric] or METRICS.cpm).field
    local out = {}
    for i, r in ipairs(records) do
        out[i] = r[field] or 0
    end
    return out
end

-- 選択可能な項目を1行に全部並べる（選択中だけ角括弧で囲む）
-- 返り値: 行テキスト, 選択中項目の開始/終了バイト
local function option_line(prefix, items, selected)
    local text = prefix
    local start, end_
    for i, item in ipairs(items) do
        if i > 1 then
            text = text .. "  "
        end
        local token = item.label
        if i == selected then
            start = #text
            token = "[" .. token .. "]"
            end_ = start + #token
        end
        text = text .. token
    end
    return text, start, end_
end

-- タイプと表示指標の選択行（2行）を組み立てる
-- 返り値: タイプ行, タイプ開始/終了, 指標行, 指標開始/終了
local function selector_lines(metric, types, selected_type)
    local type_text, type_start, type_end = option_line("  タイプ: ", types or {}, selected_type)

    local metric_items = {}
    local metric_index = 1
    for i, id in ipairs(METRIC_ORDER) do
        metric_items[#metric_items + 1] = { id = id, label = METRICS[id].label }
        if id == metric then
            metric_index = i
        end
    end
    local metric_text, metric_start, metric_end = option_line("  表示: ", metric_items, metric_index)

    return type_text, type_start, type_end, metric_text, metric_start, metric_end
end

-- 選択中（または最新）の記録から詳細2行を作る
local function detail_lines(records, index)
    local r = records[index]
    if not r then
        return "  記録を選んでね", ""
    end

    local when = r.at and os.date("%m/%d %H:%M", r.at) or "--/-- --:--"

    local line1 = string.format("  %s  %s", when, r.label or r.set_id or "")
    local line2 = string.format(
        "  CPM %d  正解 %d  ミス %d  正確率 %.1f%%  最大コンボ %d",
        r.cpm or 0,
        r.correct or 0,
        r.miss or 0,
        r.accuracy or 0,
        r.max_combo or 0
    )
    return line1, line2
end

-- グラフ・統計・詳細を lines に追加する
-- 返り値: セレクタ・グラフ・矢印の描画情報
local function append_graph(lines, records, metric, selected, opts)
    opts = opts or {}
    local type_text, type_start, type_end, metric_text, metric_start, metric_end =
        selector_lines(metric, opts.types or {}, opts.type_index or 1)

    local type_row = #lines
    lines[#lines + 1] = type_text
    local metric_row = #lines
    lines[#lines + 1] = metric_text

    local info = {
        type_row = type_row,
        type_start = type_start,
        type_end = type_end,
        metric_row = metric_row,
        metric_start = metric_start,
        metric_end = metric_end,
        -- 既存のテスト用に、最後の選択行を selector_row として公開する
        selector_row = metric_row,
        graph_rows = {},
        graph_marks = {},
    }

    if #records == 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "  まだ記録がないよ。1回遊んでみてね"
        return info
    end

    -- グラフの上に1行空ける
    lines[#lines + 1] = ""

    local index = math.max(1, math.min(#records, selected or #records))
    local values = values_for(records, metric)
    local bars = Graph.bars(values, GRAPH_ROWS)

    -- 3行の棒グラフを描き、選択中の列の位置を覚えておく
    for _, bar in ipairs(bars) do
        local row = #lines
        info.graph_rows[#info.graph_rows + 1] = row
        lines[#lines + 1] = "  " .. bar.text

        local start_col = 2 + bar.starts[index]
        info.graph_marks[#info.graph_marks + 1] = {
            row = row,
            start_col = start_col,
            end_col = start_col + #bar.cells[index],
        }
    end

    -- 実カーソルの代わりに、選択中の列を示す矢印を置く
    local arrow_row = #lines
    local arrow_start = 2 + (index - 1)
    lines[#lines + 1] = "  " .. string.rep(" ", index - 1) .. "↑"
    info.arrow_row = arrow_row
    info.arrow_start = arrow_start
    info.arrow_end = arrow_start + #"↑"

    local stats = Graph.stats(values)
    lines[#lines + 1] = string.format("  最新 %d   最高 %d   平均 %.0f", stats.latest, stats.max, stats.avg)

    local d1, d2 = detail_lines(records, index)
    lines[#lines + 1] = ""
    lines[#lines + 1] = d1
    lines[#lines + 1] = d2

    return info
end

function M:render_menu(items, selected)
    local lines = {
        "",
        "  nvim-typing",
        "",
        "  タイピングタイプを選んでね",
        "",
    }

    -- 項目ごとの0始まり行番号を覚えておく（ゲーム記録の前に区切り行を入れる）
    local item_rows = {}
    for i, item in ipairs(items) do
        if item.kind == "history" then
            lines[#lines + 1] = ""
        end
        item_rows[i] = #lines
        -- 選択中かどうかは行ハイライトだけで示す（「>」は付けない）
        lines[#lines + 1] = "    " .. item.label
    end

    -- ヘルプはウィンドウの最下行に置く
    local help_row = append_help(lines, self.height, "  [j/k] 選択    [Space] 決定    [Esc] 終了")

    self:_set(lines)
    if not self:valid() then
        return
    end
    self:_line_hl(1, "NvimTypingTitle")
    self:_line_hl(help_row, "NvimTypingHelp")
    if item_rows[selected] then
        self:_line_hl(item_rows[selected], "NvimTypingSelected")
    end
end

-- タイプ決定後のスタート待機画面
function M:render_ready(set)
    local lines = {
        "",
        "  準備OK",
        "",
        "  タイプ: " .. set.label,
        "",
    }

    local help_row = append_help(lines, self.height, "  [Space] スタート    [Esc] メニューに戻る")

    self:_set(lines)
    if self:valid() then
        self:_line_hl(1, "NvimTypingTitle")
        self:_line_hl(help_row, "NvimTypingHelp")
    end
end

function M:render_play(state)
    local lines = {
        header(state),
    }

    -- 次の連続成功ボーナスまでの進捗バー
    local bonus_row, bonus_start, bonus_fill, bonus_width
    local bar_text, bar_start, bar_fill, bar_width = bonus_bar(state)
    if bar_text then
        bonus_row = #lines
        lines[#lines + 1] = bar_text
        bonus_start, bonus_fill, bonus_width = bar_start, bar_fill, bar_width
    end

    lines[#lines + 1] = ""

    local display_row
    if state.kind == "kana" and state.display ~= state.reading then
        display_row = #lines
        lines[#lines + 1] = "  " .. state.display
    end

    local reading_row = #lines
    lines[#lines + 1] = "  " .. state.reading
    lines[#lines + 1] = ""

    local guide_row, hint_row
    if state.guide_enabled and state.kind == "kana" and #state.guide_parts > 0 then
        guide_row = #lines
        lines[#lines + 1] = "  " .. table.concat(state.guide_parts, "")
    end
    if state.kind == "kana" and state.current_text ~= "" then
        hint_row = #lines
        lines[#lines + 1] = "  " .. state.current_text .. " → " .. table.concat(state.current_variants, " / ")
    end

    -- ヘルプはウィンドウの最下行に置く
    local help_row = append_help(lines, self.height, "  [Esc] やめる")

    self:_set(lines)
    if not self:valid() then
        return
    end

    self:_line_hl(0, "NvimTypingHeader")
    self:_line_hl(help_row, "NvimTypingHelp")
    -- バーは塗りつぶし部分=緑、残り=グレー
    if bonus_row then
        self:_mark(bonus_row, bonus_start, bonus_start + bonus_fill, "NvimTypingDone")
        self:_mark(bonus_row, bonus_start + bonus_fill, bonus_start + bonus_width, "NvimTypingPending")
    end
    if display_row then
        self:_line_hl(display_row, "NvimTypingDisplay")
    end

    -- 読み行をセグメント単位で色分け
    local col = 2
    for i, seg in ipairs(state.segments) do
        local group
        if i <= state.progress then
            group = "NvimTypingDone"
        elseif i == state.progress + 1 then
            group = "NvimTypingCurrent"
        else
            group = "NvimTypingPending"
        end
        vim.api.nvim_buf_set_extmark(self.buf, ns, reading_row, col, {
            end_col = col + #seg.text,
            hl_group = group,
        })
        col = col + #seg.text
    end

    -- ローマ字ガイドも読み行と同じように進捗を色分け
    -- 完了=緑 / 現在セグメントの打鍵済みprefix=緑 / 残り=下線 / 未入力=グレー
    if guide_row then
        local gcol = 2
        for i, seg in ipairs(state.segments) do
            local v = state.guide_parts[i] or seg.variants[1]
            if i <= state.progress then
                self:_mark(guide_row, gcol, gcol + #v, "NvimTypingDone")
            elseif i == state.progress + 1 then
                local p = longest_prefix(v, state.partials)
                if p then
                    self:_mark(guide_row, gcol, gcol + #p, "NvimTypingDone")
                    self:_mark(guide_row, gcol + #p, gcol + #v, "NvimTypingCurrent")
                else
                    self:_mark(guide_row, gcol, gcol + #v, "NvimTypingCurrent")
                end
            else
                self:_mark(guide_row, gcol, gcol + #v, "NvimTypingPending")
            end
            gcol = gcol + #v
        end
    end

    -- 候補（ju / jyu / zyu）のうち、打鍵済みprefixを緑にする
    if hint_row then
        local hcol = #("  " .. state.current_text .. " → ")
        for _, v in ipairs(state.current_variants) do
            local p = longest_prefix(v, state.partials)
            if p then
                self:_mark(hint_row, hcol, hcol + #p, "NvimTypingDone")
            end
            hcol = hcol + #v + #" / "
        end
    end

    -- カーソルを現在のセグメント先頭へ
    local cur = math.min(state.progress + 1, #state.segments)
    local ccol = 2
    for i = 1, cur - 1 do
        ccol = ccol + #state.segments[i].text
    end
    pcall(vim.api.nvim_win_set_cursor, self.win, { reading_row + 1, ccol })

    -- ミス時の赤フラッシュで塗るお題の行と、再描画用の状態を覚えておく
    self.last_state = state
    self.prompt_rows = {}
    -- nil が混ざると ipairs が止まるので、1件ずつ追加する
    for _, row in ipairs({ display_row or false, reading_row or false, guide_row or false, hint_row or false }) do
        if row then
            self.prompt_rows[#self.prompt_rows + 1] = row
        end
    end
end

-- 毎tickの更新はヘッダ行だけ差し替える（ちらつき防止）
function M:update_header(state)
    if not self:valid() then
        return
    end
    vim.bo[self.buf].modifiable = true
    vim.api.nvim_buf_set_lines(self.buf, 0, 1, false, { header(state) })
    vim.bo[self.buf].modifiable = false
end

-- グラフ画面の色付け（フォーカス中の項目を強調する）
function M:_apply_graph_focus(info, focus)
    self:_line_hl(info.type_row, "NvimTypingHeader")
    self:_line_hl(info.metric_row, "NvimTypingHeader")

    -- フォーカス中のタイプ／指標だけを選択色で強調する
    if focus == "type" then
        self:_mark(info.type_row, info.type_start, info.type_end, "NvimTypingSelected")
    elseif focus == "metric" then
        self:_mark(info.metric_row, info.metric_start, info.metric_end, "NvimTypingSelected")
    end

    -- グラフ本体の色と、選択中の列・矢印を強調する
    for _, row in ipairs(info.graph_rows) do
        self:_line_hl(row, "NvimTypingDone")
    end
    for _, m in ipairs(info.graph_marks) do
        self:_mark(m.row, m.start_col, m.end_col, "NvimTypingSelected", 5000)
    end
    if info.arrow_row then
        -- グラフにフォーカス中は矢印も選択色にして、どこを操作中かわかるようにする
        local group = focus == "graph" and "NvimTypingSelected" or "NvimTypingCurrent"
        self:_mark(info.arrow_row, info.arrow_start, info.arrow_end, group, 5000)
    end

    self.graph_rows = info.graph_rows
    self.graph_type_row = info.type_row
    self.graph_selector_row = info.selector_row
end

-- ゲーム記録画面
function M:render_history(records, metric, selected, opts)
    opts = opts or {}
    local lines = {
        "",
        string.format("  ゲーム記録（直近%d回）", #records),
        "",
    }

    local graph_opts = {
        types = opts.types or {},
        type_index = opts.type_index or 1,
    }
    local info = append_graph(lines, records, metric, selected, graph_opts)

    -- ヘルプはウィンドウの最下行に置く
    local help_row = append_help(lines, self.height, "  [Tab] フォーカス  [h/l] 変更  [Esc] メニュー")

    self:_set(lines)
    if not self:valid() then
        return
    end
    self:_line_hl(1, "NvimTypingTitle")
    self:_line_hl(help_row, "NvimTypingHelp")
    self:_apply_graph_focus(info, opts.focus)

    -- 実カーソルはグラフの上に置かない
    self:_park_cursor()
end

function M:render_result(stats, records, metric, selected, opts)
    opts = opts or {}
    local lines = {
        "",
        "  結果",
        "",
        string.format("  正解打鍵数 %d    ミス %d", stats.correct, stats.miss),
        string.format("  正確率 %.1f%%    CPM %d", stats.accuracy, stats.cpm),
        string.format("  最大コンボ %d", stats.max_combo),
        "",
    }

    local graph_opts = {
        types = opts.types or {},
        type_index = opts.type_index or 1,
    }
    local info = append_graph(lines, records or {}, metric, selected, graph_opts)

    -- ヘルプはウィンドウの最下行に置く
    local help_row =
        append_help(lines, self.height, "  [Tab] フォーカス  [h/l] 変更  [Space] もう一度  [Esc] メニュー")

    self:_set(lines)
    if not self:valid() then
        return
    end
    self:_line_hl(1, "NvimTypingTitle")
    self:_line_hl(help_row, "NvimTypingHelp")
    self:_apply_graph_focus(info, opts.focus)

    -- 実カーソルはグラフの上に置かない
    self:_park_cursor()
end

function M:close()
    self:_clear_flash()
    if self.win and vim.api.nvim_win_is_valid(self.win) then
        vim.api.nvim_win_close(self.win, true)
    end
    self.win = nil
    self.buf = nil
end

return M

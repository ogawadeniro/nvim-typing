-- フローティングウィンドウの描画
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
    -- ミス時にお題の背景を赤くフラッシュさせる
    hl("NvimTypingMissFlash", { bg = "#a02020", ctermbg = 124 })
end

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

function M.new(cfg)
    setup_highlights()
    return setmetatable({
        cfg = cfg,
        width = math.max(40, cfg.window.width),
        height = math.max(10, cfg.window.height),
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

function M:render_menu(sets, selected)
    local lines = {
        "",
        "  nvim-typing",
        "",
        "  タイピングタイプを選んでね",
        "",
    }
    local first_item = #lines + 1
    for _, set in ipairs(sets) do
        -- 選択中かどうかは行ハイライトだけで示す（「>」は付けない）
        lines[#lines + 1] = "    " .. set.label
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "  [j/k] 選択    [Space] 決定    [Esc] 終了"

    self:_set(lines)
    if not self:valid() then
        return
    end
    self:_line_hl(1, "NvimTypingTitle")
    -- extmarkのrowは0始まりなので、1始まりの行番号から1引く
    self:_line_hl(first_item + selected - 2, "NvimTypingSelected")
end

-- タイプ決定後のスタート待機画面
function M:render_ready(set)
    local lines = {
        "",
        "  準備OK",
        "",
        "  タイプ: " .. set.label,
        "",
        "  [Space] スタート",
        "  [Esc] メニューに戻る",
    }
    self:_set(lines)
    if self:valid() then
        self:_line_hl(1, "NvimTypingTitle")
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

    lines[#lines + 1] = ""
    lines[#lines + 1] = "  [Esc] やめる"

    self:_set(lines)
    if not self:valid() then
        return
    end

    self:_line_hl(0, "NvimTypingHeader")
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

function M:render_result(stats)
    local lines = {
        "",
        "  結果",
        "",
        string.format("  正解打鍵数   %d", stats.correct),
        string.format("  ミス         %d", stats.miss),
        string.format("  正確率       %.1f%%", stats.accuracy),
        string.format("  CPM          %d", stats.cpm),
        string.format("  最大コンボ   %d", stats.max_combo),
        "",
        "  [Space] もう一度    [Esc] メニュー",
    }
    self:_set(lines)
    if self:valid() then
        self:_line_hl(1, "NvimTypingTitle")
    end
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

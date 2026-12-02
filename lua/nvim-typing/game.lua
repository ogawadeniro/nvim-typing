-- ゲームの状態機械（menu → playing → result）
local UI = require("nvim-typing.ui")
local Input = require("nvim-typing.input")
local Timer = require("nvim-typing.timer")
local Session = require("nvim-typing.session")
local Segment = require("nvim-typing.romaji.segment")
local Matcher = require("nvim-typing.romaji.matcher")
local Sets = require("nvim-typing.sets")

local M = {}
M.__index = M

-- Fisher-Yates シャッフル（お題を一巡させてから再シャッフル）
local function shuffle(list)
    local out = {}
    for i, v in ipairs(list) do
        out[i] = v
    end
    for i = #out, 2, -1 do
        local j = math.random(i)
        out[i], out[j] = out[j], out[i]
    end
    return out
end

-- ガイド用の代表ローマ字列
local function build_guide(segments)
    local parts = {}
    for _, seg in ipairs(segments) do
        parts[#parts + 1] = seg.variants[1]
    end
    return table.concat(parts, "")
end

-- 現在セグメントで実際に打たれている表記を選ぶ
-- 例: じゅ は j → ju、z → zyu、jy → jyu のように追従する
local function active_variant(seg, partials)
    local best = nil
    for _, p in ipairs(partials or {}) do
        if #p > 0 and (not best or #p > #best) then
            best = p
        end
    end
    if not best then
        return seg.variants[1]
    end
    for _, v in ipairs(seg.variants) do
        if v:sub(1, #best) == best then
            return v
        end
    end
    return seg.variants[1]
end

-- ガイドの各セグメント表記を組み立てる
-- 完了済みセグメントは実際に打った表記、現在セグメントは入力中の表記、
-- 未入力セグメントは代表表記を使う
local function build_guide_parts(segments, progress, partials, chosen)
    local parts = {}
    for i, seg in ipairs(segments) do
        if i <= progress then
            parts[i] = (chosen and chosen[i]) or seg.variants[1]
        elseif i == progress + 1 then
            parts[i] = active_variant(seg, partials)
        else
            parts[i] = seg.variants[1]
        end
    end
    return parts
end

-- 現在セグメントの候補表示はUI側で組み立てる（打鍵済みprefixを色分けするため）

-- 外部API: 設定と初期タイプを受け取ってゲームを始める
function M.start(cfg, initial_type)
    math.randomseed(os.time())
    local sets = Sets.load(cfg)
    if #sets == 0 then
        vim.notify("nvim-typing: お題セットが見つからないよ", vim.log.levels.ERROR)
        return
    end

    local self = setmetatable({}, M)
    self.cfg = cfg
    self.sets = sets
    self.state = "menu"
    self.selected = 1
    self.closed = false

    if initial_type then
        for i, s in ipairs(sets) do
            if s.id == initial_type then
                self.selected = i
                break
            end
        end
    end

    self:open()
    return self
end

function M:open()
    self.ui = UI.new(self.cfg)
    self.ui:open()
    Input.attach(self.ui.buf, function(key)
        self:on_key(key)
    end)

    -- ウィンドウが手動で閉じられたらタイマーも止める
    self.augroup = vim.api.nvim_create_augroup("NvimTypingGame", { clear = true })
    vim.api.nvim_create_autocmd("WinClosed", {
        group = self.augroup,
        callback = function(ev)
            if self.ui and self.ui.win and tonumber(ev.match) == self.ui.win then
                self:close()
            end
        end,
    })

    self:render_menu()
end

function M:close()
    if self.closed then
        return
    end
    self.closed = true
    if self.timer then
        self.timer:destroy()
        self.timer = nil
    end
    if self.augroup then
        pcall(vim.api.nvim_del_augroup_by_id, self.augroup)
        self.augroup = nil
    end
    if self.ui then
        self.ui:close()
        self.ui = nil
    end
end

function M:to_menu()
    if self.timer then
        self.timer:destroy()
        self.timer = nil
    end
    self.state = "menu"
    self.session = nil
    self.current = nil
    self.matcher = nil
    self:render_menu()
end

function M:render_menu()
    if self.ui then
        self.ui:render_menu(self.sets, self.selected)
    end
end

function M:on_key(key)
    if self.closed then
        return
    end
    if self.state == "menu" then
        self:menu_key(key)
    elseif self.state == "ready" then
        self:ready_key(key)
    elseif self.state == "playing" then
        self:play_key(key)
    elseif self.state == "result" then
        self:result_key(key)
    end
end

function M:menu_key(key)
    if key == "<Esc>" or key == "<C-c>" or key == "q" then
        return self:close()
    end
    if key == "j" then
        self.selected = self.selected % #self.sets + 1
    elseif key == "k" then
        self.selected = (self.selected - 2) % #self.sets + 1
    elseif key == " " or key == "\r" then
        -- ここでは開始せず、スタート待機画面へ移動する
        return self:enter_ready()
    elseif key:match("^%d$") then
        local n = tonumber(key)
        if n >= 1 and n <= #self.sets then
            self.selected = n
        else
            return
        end
    else
        return
    end
    self:render_menu()
end

-- タイプ決定 → スタート待機画面
function M:enter_ready()
    self.state = "ready"
    if self.ui then
        self.ui:render_ready(self.sets[self.selected])
    end
end

-- 待機画面では Space で開始、Esc でメニューへ戻る
function M:ready_key(key)
    if key == "<C-c>" then
        return self:close()
    end
    if key == "<Esc>" then
        return self:to_menu()
    end
    if key == " " or key == "\r" then
        return self:begin_round()
    end
end

function M:begin_round()
    self.set = self.sets[self.selected]
    self.queue = shuffle(self.set.prompts)
    self.session = Session.new(self.cfg.bonus)
    self.state = "playing"
    self.round_start = vim.uv.hrtime()
    self.bonus_total = 0

    if self.timer then
        self.timer:destroy()
    end
    self.timer = Timer.new({
        on_tick = function(remaining)
            self:on_tick(remaining)
        end,
        on_finish = function()
            self:finish()
        end,
    })

    self:next_prompt()
    self.timer:start(self.cfg.time_limit * 1000)
    self:render_play()
end

function M:next_prompt()
    local attempts = 0
    while true do
        if #self.queue == 0 then
            self.queue = shuffle(self.set.prompts)
        end
        local entry = table.remove(self.queue, 1)
        local built = Segment.build(entry, self.set.kind)
        if #built.segments > 0 then
            self.current = built
            self.matcher = Matcher.new(built.segments)
            self.guide = build_guide(built.segments)
            return
        end
        attempts = attempts + 1
        if attempts > #self.set.prompts then
            -- 全お題が空だった場合の保険
            self.current = nil
            self.matcher = nil
            return
        end
    end
end

function M:play_key(key)
    if key == "<Esc>" or key == "<C-c>" then
        return self:to_menu()
    end
    if key == "\r" or not self.matcher then
        return
    end

    local result = self.matcher:feed(key)
    local missed = result == "miss"
    if missed then
        self.session:record_miss()
    else
        local bonus = self.session:record_correct()
        if bonus then
            self.timer:extend(bonus * 1000)
            self.bonus_total = self.bonus_total + bonus
        end
    end

    if result == "complete" then
        self:next_prompt()
    end

    self:render_play()

    -- 描画でextmarkがクリアされるので、フラッシュは描画後に付ける
    if missed and self.cfg.miss_flash and self.ui then
        self.ui:flash_miss()
    end
end

function M:view()
    local seg, partials = nil, {}
    local guide_parts = {}
    if self.current and self.matcher then
        local progress = self.matcher:progress()
        seg = self.current.segments[progress + 1]
        partials = self.matcher:partials()
        guide_parts = build_guide_parts(self.current.segments, progress, partials, self.matcher:chosen())
    end

    return {
        remaining = self.timer and self.timer:remaining_ms() or 0,
        correct = self.session and self.session.correct or 0,
        combo = self.session and self.session.combo or 0,
        miss = self.session and self.session.miss or 0,
        display = self.current and self.current.display or "",
        reading = self.current and self.current.reading or "",
        segments = self.current and self.current.segments or {},
        progress = self.matcher and self.matcher:progress() or 0,
        kind = self.set and self.set.kind or "latin",
        guide = table.concat(guide_parts, ""),
        guide_parts = guide_parts,
        guide_enabled = self.cfg.show_romaji_guide,
        current_text = seg and seg.text or "",
        current_variants = seg and seg.variants or {},
        partials = partials,
        -- 次の連続成功ボーナスまでの進捗
        bonus = self.session and self.session:next_bonus() or nil,
    }
end

function M:render_play()
    if self.ui then
        self.ui:render_play(self:view())
    end
end

function M:on_tick(_)
    if self.state ~= "playing" then
        return
    end
    if self.ui then
        self.ui:update_header(self:view())
    end
end

function M:finish()
    if self.state ~= "playing" then
        return
    end
    self.state = "result"
    if self.timer then
        self.timer:destroy()
        self.timer = nil
    end

    local elapsed = (vim.uv.hrtime() - self.round_start) / 1e9
    local s = self.session
    self.stats = {
        correct = s.correct,
        miss = s.miss,
        accuracy = s:accuracy(),
        cpm = elapsed > 0 and math.floor(s.correct / elapsed * 60 + 0.5) or 0,
        max_combo = s.max_combo,
    }

    if self.ui then
        self.ui:render_result(self.stats)
    end
end

function M:result_key(key)
    if key == "<C-c>" then
        return self:close()
    end
    if key == "<Esc>" then
        return self:to_menu()
    end
    if key == " " or key == "\r" then
        return self:begin_round()
    end
end

return M

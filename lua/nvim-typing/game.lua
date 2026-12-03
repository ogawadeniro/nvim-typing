-- ゲームの状態機械（menu → playing → result）
local UI = require("nvim-typing.ui")
local Input = require("nvim-typing.input")
local Timer = require("nvim-typing.timer")
local Session = require("nvim-typing.session")
local Segment = require("nvim-typing.romaji.segment")
local Matcher = require("nvim-typing.romaji.matcher")
local Sets = require("nvim-typing.sets")
local History = require("nvim-typing.history")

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

-- メニュー項目（タイプ一覧＋ゲーム記録）を組み立てる
local function build_menu(sets, cfg)
    local items = {}
    for _, s in ipairs(sets) do
        items[#items + 1] = { kind = "set", set = s, label = s.label }
    end
    local size = (cfg and cfg.history_size) or 50
    items[#items + 1] = { kind = "history", label = string.format("ゲーム記録（直近%d回）", size) }
    return items
end

-- グラフの表示指標を切り替える
local function toggle_metric(metric)
    if metric == "cpm" then
        return "correct"
    end
    return "cpm"
end

-- グラフのカーソル移動キー（h/l と ←/→）
local function graph_delta(key)
    if key == "h" or key == "<Left>" then
        return -1
    end
    if key == "l" or key == "<Right>" then
        return 1
    end
    return nil
end

-- グラフのフォーカス順（タイプ → 表示指標 → グラフ）
local FOCUS_ORDER = { "type", "metric", "graph" }

-- Tab で次のフォーカスへ回す
local function next_focus(focus)
    for i, v in ipairs(FOCUS_ORDER) do
        if v == focus then
            return FOCUS_ORDER[i % #FOCUS_ORDER + 1]
        end
    end
    return "graph"
end

-- タイプ選択肢（すべて＋設定済みのタイプ＋履歴にだけ残っているタイプ）を作る
local function graph_types(sets, records)
    local types = { { id = "all", label = "すべて" } }
    local seen = { all = true }

    for _, s in ipairs(sets or {}) do
        if s.id and not seen[s.id] then
            seen[s.id] = true
            types[#types + 1] = { id = s.id, label = s.label or s.id }
        end
    end

    -- 設定から消えたタイプの履歴も選べるようにする
    for _, r in ipairs(records or {}) do
        local id = r.set_id or r.label
        if id and not seen[id] then
            seen[id] = true
            types[#types + 1] = { id = id, label = r.label or id }
        end
    end

    return types
end

-- タイプIDに一致する履歴だけ返す（all は全件）
local function filter_records(records, type_id)
    if not type_id or type_id == "all" then
        return records or {}
    end
    local out = {}
    for _, r in ipairs(records or {}) do
        if (r.set_id or r.label) == type_id then
            out[#out + 1] = r
        end
    end
    return out
end

-- タイプIDが選択肢の何番目かを返す（見つからなければ先頭）
local function type_index(types, type_id)
    for i, t in ipairs(types) do
        if t.id == type_id then
            return i
        end
    end
    return 1
end

-- タイプIDに対応する表示名を返す
local function type_label(types, type_id)
    for _, t in ipairs(types) do
        if t.id == type_id then
            return t.label
        end
    end
    return "すべて"
end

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
    self.menu = build_menu(sets, cfg)
    self.state = "menu"
    self.selected = 1
    self.closed = false
    self.history_metric = "cpm"
    self.graph_selected = nil
    -- グラフのフォーカス位置と、選択中のタイプ（all は全タイプ）
    self.graph_focus = "graph"
    self.graph_type = "all"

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
    self.graph_selected = nil
    self.graph_focus = "graph"
    self:render_menu()
end

function M:render_menu()
    if self.ui then
        self.ui:render_menu(self.menu, self.selected)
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
    elseif self.state == "history" then
        self:history_key(key)
    elseif self.state == "result" then
        self:result_key(key)
    end
end

function M:menu_key(key)
    if key == "<Esc>" or key == "<C-c>" or key == "q" then
        return self:close()
    end
    if key == "j" then
        self.selected = self.selected % #self.menu + 1
    elseif key == "k" then
        self.selected = (self.selected - 2) % #self.menu + 1
    elseif key == " " or key == "\r" then
        local item = self.menu[self.selected]
        if item and item.kind == "history" then
            return self:open_history()
        end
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
    local item = self.menu[self.selected]
    if self.ui and item and item.set then
        self.ui:render_ready(item.set)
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

-- ゲーム記録画面を開く
function M:open_history()
    self.state = "history"
    self.history = History.load(self.cfg)
    self.graph_type = "all"
    self.graph_focus = "graph"
    self.graph_selected = nil
    self:render_history()
end

-- 選択中タイプの選択肢と、絞り込んだ履歴を返す
-- タイプが消えていた場合は「すべて」に戻すよ
function M:graph_view(records)
    local types = graph_types(self.sets, records)
    local idx = type_index(types, self.graph_type)
    self.graph_type = types[idx].id
    return types, filter_records(records, self.graph_type)
end

function M:render_history()
    if self.ui then
        local types, records = self:graph_view(self.history or {})
        self.ui:render_history(records, self.history_metric, self.graph_selected, {
            type_label = type_label(types, self.graph_type),
            focus = self.graph_focus,
            context = "history",
        })
    end
end

-- グラフ画面共通のキー操作
-- Tab でフォーカスを回し、h/l でフォーカス中の項目を変更するよ
function M:graph_key(key, records, rerender)
    if key == "<Tab>" then
        self.graph_focus = next_focus(self.graph_focus)
        return rerender()
    end

    local delta = graph_delta(key)
    if not delta then
        return
    end

    if self.graph_focus == "type" then
        local types = graph_types(self.sets, records)
        local idx = type_index(types, self.graph_type)
        idx = (idx - 1 + delta) % #types + 1
        self.graph_type = types[idx].id
        -- タイプを変えたら、そのタイプの最新記録を選び直す
        self.graph_selected = nil
        return rerender()
    end

    if self.graph_focus == "metric" then
        -- 指標は2つだけなので、h/l のどちらでも切り替わるよ
        self.history_metric = toggle_metric(self.history_metric)
        return rerender()
    end

    local list = filter_records(records, self.graph_type)
    if #list > 0 then
        local n = #list
        local idx = math.max(1, math.min(n, (self.graph_selected or n) + delta))
        if idx ~= self.graph_selected then
            self.graph_selected = idx
            rerender()
        end
    end
end

-- 履歴画面のキー操作
function M:history_key(key)
    if key == "<C-c>" or key == "q" then
        return self:close()
    end
    if key == "<Esc>" then
        return self:to_menu()
    end
    self:graph_key(key, self.history, function()
        self:render_history()
    end)
end

function M:begin_round()
    local item = self.menu[self.selected]
    if not item or not item.set then
        return
    end
    self.set = item.set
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

    -- 今回の結果を履歴に追記して、グラフ用の履歴を保持する
    local record = {
        at = os.time(),
        set_id = self.set and self.set.id or "",
        label = self.set and self.set.label or "",
        correct = self.stats.correct,
        miss = self.stats.miss,
        accuracy = self.stats.accuracy,
        cpm = self.stats.cpm,
        max_combo = self.stats.max_combo,
        duration = math.floor(elapsed * 10 + 0.5) / 10,
    }
    self.result_history = History.append(record, self.cfg)
    -- 結果画面では遊んだタイプのグラフを最初に表示するよ
    self.graph_type = self.set and self.set.id or "all"
    self.graph_focus = "graph"
    self.graph_selected = nil
    self:render_result()
end

function M:render_result()
    if self.ui then
        local types, records = self:graph_view(self.result_history or {})
        -- 「今回」表示は、遊んだタイプ（またはすべて）を見ているときだけにする
        local played = self.set and self.set.id or "all"
        local context = (self.graph_type == "all" or self.graph_type == played) and "result" or "history"
        self.ui:render_result(self.stats, records, self.history_metric, self.graph_selected, {
            type_label = type_label(types, self.graph_type),
            focus = self.graph_focus,
            context = context,
        })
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
    self:graph_key(key, self.result_history, function()
        self:render_result()
    end)
end

return M

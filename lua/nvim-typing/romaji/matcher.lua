-- ローマ字入力のNFA判定エンジン
-- 状態 = (完了したセグメント数, 現在セグメントの打鍵途中文字列, 各セグメントで使った表記)
-- 打ったキーが受理表記のprefixにしかなり得ないときだけ受理するので、
-- 「j を打ったのに zyu が成功する」ようなことは構造的に起きないよ。
local M = {}
M.__index = M

local function chosen_len(chosen)
    local n = 0
    for _, v in pairs(chosen) do
        n = n + #v
    end
    return n
end

local function copy_chosen(chosen)
    local out = {}
    for k, v in pairs(chosen) do
        out[k] = v
    end
    return out
end

function M.new(segments)
    return setmetatable({
        segments = segments,
        -- 各状態は idx個完了し、次のセグメントを partial まで打っている
        states = { { idx = 0, partial = "", chosen = {} } },
    }, M)
end

-- 1キー入力して結果を返す
-- "correct" | "complete" | "miss"
function M:feed(key)
    local next_states = {}
    local accepted = false

    -- (idx, partial) が同じなら今後の受理判定は同じなので、
    -- 表示用の chosen が長い方（より多く打った解釈）を残す
    local function add(state)
        accepted = true
        local k = state.idx .. "\0" .. state.partial
        local cur = next_states[k]
        if not cur or chosen_len(state.chosen) > chosen_len(cur.chosen) then
            next_states[k] = state
        end
    end

    for _, st in ipairs(self.states) do
        local seg = self.segments[st.idx + 1]
        if seg then
            local np = st.partial .. key

            -- 受理表記と完全一致 → 次のセグメントへ
            for _, v in ipairs(seg.variants) do
                if v == np then
                    local chosen = copy_chosen(st.chosen)
                    chosen[st.idx + 1] = v
                    add({ idx = st.idx + 1, partial = "", chosen = chosen })
                    break
                end
            end

            -- 受理表記の途中 → 同じセグメントで継続
            for _, v in ipairs(seg.variants) do
                if #np < #v and v:sub(1, #np) == np then
                    add({ idx = st.idx, partial = np, chosen = st.chosen })
                    break
                end
            end
        end
    end

    if not accepted then
        -- ミスっても状態は保持する（打ち直し不要）
        return "miss"
    end

    self.states = {}
    for _, st in pairs(next_states) do
        self.states[#self.states + 1] = st
    end

    if self:is_complete() then
        return "complete"
    end
    return "correct"
end

function M:is_complete()
    local total = #self.segments
    if total == 0 then
        return true
    end
    for _, st in ipairs(self.states) do
        if st.idx == total and st.partial == "" then
            return true
        end
    end
    return false
end

-- 完了済みセグメント数（ハイライト用）
function M:progress()
    local max = 0
    for _, st in ipairs(self.states) do
        if st.idx > max then
            max = st.idx
        end
    end
    return max
end

-- 現在セグメントの打鍵途中文字列（表示用）
function M:partials()
    local idx = self:progress()
    local seen, list = {}, {}
    for _, st in ipairs(self.states) do
        if st.idx == idx and st.partial ~= "" and not seen[st.partial] then
            seen[st.partial] = true
            list[#list + 1] = st.partial
        end
    end
    table.sort(list)
    return list
end

-- 各セグメントで実際に使った表記（ガイド表示用）
function M:chosen()
    local best = nil
    for _, st in ipairs(self.states) do
        if
            not best
            or st.idx > best.idx
            or (st.idx == best.idx and chosen_len(st.chosen) > chosen_len(best.chosen))
            or (
                st.idx == best.idx
                and chosen_len(st.chosen) == chosen_len(best.chosen)
                and #st.partial > #best.partial
            )
        then
            best = st
        end
    end
    return best and best.chosen or {}
end

return M

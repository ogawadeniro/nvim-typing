-- スパークライン・棒グラフ描画と統計のユーティリティ
local M = {}

-- 下から上へ8段階のブロック文字
M.CHARS = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }

-- 値の配列を 1..steps の段階に変換する
-- steps を省略すると従来どおり8段階になるよ
function M.levels(values, steps)
    steps = math.max(2, math.floor(steps or 8))

    local min, max
    for _, v in ipairs(values) do
        if not min or v < min then
            min = v
        end
        if not max or v > max then
            max = v
        end
    end

    local levels = {}
    if not min then
        return levels
    end

    -- 全部同じ値なら真ん中の段階にする
    if max == min then
        local mid = math.ceil(steps / 2)
        for _ = 1, #values do
            levels[#levels + 1] = mid
        end
        return levels
    end

    for _, v in ipairs(values) do
        local lv = math.floor((v - min) / (max - min) * (steps - 1)) + 1
        levels[#levels + 1] = math.max(1, math.min(steps, lv))
    end
    return levels
end

-- 値の配列を1行のスパークラインにする
function M.sparkline(values)
    local levels = M.levels(values)
    local parts = {}
    for i, lv in ipairs(levels) do
        parts[i] = M.CHARS[lv]
    end
    return table.concat(parts, "")
end

-- 値の配列を複数行の縦棒グラフにする
-- 1ゲーム=1列で、1行8段階 × rows行の高さで表現するよ
-- 返り値: 上から下への行テーブル
--   { text = 行テキスト, starts = 各列の開始バイト位置, cells = 各列の文字 }
function M.bars(values, rows)
    rows = math.max(1, math.floor(rows or 3))
    local per_row = #M.CHARS
    local levels = M.levels(values, rows * per_row)

    local out = {}
    for r = 1, rows do
        local from_bottom = rows - r
        local cells = {}
        local starts = {}
        local parts = {}
        local offset = 0

        for i, lv in ipairs(levels) do
            local remain = lv - from_bottom * per_row
            local cell
            if remain >= per_row then
                cell = M.CHARS[per_row]
            elseif remain > 0 then
                cell = M.CHARS[remain]
            else
                cell = " "
            end

            cells[i] = cell
            starts[i] = offset
            parts[i] = cell
            offset = offset + #cell
        end

        out[r] = { text = table.concat(parts), starts = starts, cells = cells }
    end
    return out
end

-- 最新・最小・最大・平均を返す（空なら nil）
function M.stats(values)
    if #values == 0 then
        return nil
    end

    local min, max, sum = values[1], values[1], 0
    for _, v in ipairs(values) do
        if v < min then
            min = v
        end
        if v > max then
            max = v
        end
        sum = sum + v
    end

    return {
        latest = values[#values],
        min = min,
        max = max,
        avg = sum / #values,
    }
end

return M

-- スパークライン描画と統計のユーティリティ
local M = {}

-- 下から上へ8段階のブロック文字
M.CHARS = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }

-- 値の配列を 1..8 の段階に変換する
function M.levels(values)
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
        for _ = 1, #values do
            levels[#levels + 1] = 4
        end
        return levels
    end

    for _, v in ipairs(values) do
        local lv = math.floor((v - min) / (max - min) * 7) + 1
        levels[#levels + 1] = math.max(1, math.min(8, lv))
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

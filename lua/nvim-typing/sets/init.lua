-- sets/*.lua を自動探索して読み込むよ。
-- ファイルを追加するだけで新しいタイピングタイプが増える（init.lua の編集は不要）。
local M = {}

local function is_array(t)
    return type(t) == "table" and #t > 0
end

-- 設定の sets で既存セットを上書き／追加する
local function apply_overrides(sets, overrides)
    local index = {}
    for i, s in ipairs(sets) do
        index[s.id] = i
    end
    for _, extra in ipairs(overrides or {}) do
        if extra.id and index[extra.id] then
            sets[index[extra.id]] = extra
        else
            sets[#sets + 1] = extra
            index[extra.id] = #sets
        end
    end
end

function M.load(cfg)
    local sets = {}
    local seen = {}
    local files = vim.api.nvim_get_runtime_file("lua/nvim-typing/sets/*.lua", true)

    for _, path in ipairs(files) do
        if not path:match("init%.lua$") then
            local chunk = loadfile(path)
            local ok, set = false, nil
            if chunk then
                ok, set = pcall(chunk)
            end
            if ok and type(set) == "table" and set.id and type(set.prompts) == "table" and is_array(set.prompts) then
                -- runtimepath に同じプラグインが二重に入っていても重複させない
                -- （先に見つかった方、つまり rtp の優先順位が高い方を採用する）
                if not seen[set.id] then
                    seen[set.id] = true
                    set.kind = set.kind or "latin"
                    sets[#sets + 1] = set
                end
            else
                vim.notify("nvim-typing: お題セットを読み込めなかったよ: " .. path, vim.log.levels.WARN)
            end
        end
    end

    apply_overrides(sets, cfg and cfg.sets)

    table.sort(sets, function(a, b)
        local ao, bo = a.order or 100, b.order or 100
        if ao ~= bo then
            return ao < bo
        end
        return (a.label or a.id) < (b.label or b.id)
    end)

    return sets
end

return M

-- リザルト履歴の保存・読み込み
-- 直近 N 件だけを JSON で stdpath("data") 配下に保存するよ。
local M = {}

local DEFAULT_SIZE = 50

local function default_path()
    return vim.fn.stdpath("data") .. "/nvim-typing/history.json"
end

-- 履歴ファイルのパス（設定で上書きできる）
function M.path(cfg)
    if cfg and cfg.history_path then
        return cfg.history_path
    end
    return default_path()
end

-- 保持する件数（最低1件）
local function limit(cfg)
    local n = (cfg and cfg.history_size) or DEFAULT_SIZE
    if type(n) ~= "number" or n < 1 then
        n = DEFAULT_SIZE
    end
    return math.floor(n)
end

-- 最新 N 件だけ残す（並びは古い→新しい）
function M.trim(records, n)
    local out = {}
    local first = math.max(1, #records - n + 1)
    for i = first, #records do
        out[#out + 1] = records[i]
    end
    return out
end

-- 数値以外が入っていたらデフォルト値に置き換える
local function number_or(v, default)
    if type(v) == "number" then
        return v
    end
    return default
end

-- 履歴を古い順で返す。ファイルが無い・壊れている場合は空になるよ。
function M.load(cfg)
    local path = M.path(cfg)
    if vim.fn.filereadable(path) == 0 then
        return {}
    end

    local ok, data = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    end)
    if not ok or type(data) ~= "table" then
        vim.notify("nvim-typing: 履歴ファイルを読めなかったので初期化するよ: " .. path, vim.log.levels.WARN)
        return {}
    end

    -- cpm を持つレコードだけ拾い、数値項目は型をそろえる（壊れた要素は無視）
    local records = {}
    for _, r in ipairs(data) do
        if type(r) == "table" and type(r.cpm) == "number" then
            records[#records + 1] = {
                at = type(r.at) == "number" and r.at or nil,
                set_id = type(r.set_id) == "string" and r.set_id or nil,
                label = type(r.label) == "string" and r.label or nil,
                correct = number_or(r.correct, 0),
                miss = number_or(r.miss, 0),
                accuracy = number_or(r.accuracy, 0),
                cpm = r.cpm,
                max_combo = number_or(r.max_combo, 0),
                duration = number_or(r.duration, 0),
            }
        end
    end
    return M.trim(records, limit(cfg))
end

-- 履歴を保存する。失敗してもゲームは止めないよ。
function M.save(records, cfg)
    local path = M.path(cfg)
    local dir = vim.fn.fnamemodify(path, ":h")
    if vim.fn.isdirectory(dir) == 0 then
        vim.fn.mkdir(dir, "p")
    end

    local ok, err = pcall(function()
        local f = assert(io.open(path, "w"))
        f:write(vim.json.encode(M.trim(records, limit(cfg))))
        f:close()
    end)
    if not ok then
        vim.notify("nvim-typing: 履歴を保存できなかったよ: " .. tostring(err), vim.log.levels.WARN)
    end
    return ok
end

-- 1件追記して、保存後の履歴（古い→新しい）を返す
function M.append(record, cfg)
    local records = M.load(cfg)
    records[#records + 1] = record
    records = M.trim(records, limit(cfg))
    M.save(records, cfg)
    return records
end

return M

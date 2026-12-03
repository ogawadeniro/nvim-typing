-- リザルト履歴の保存・読み込みテスト
local History = require("nvim-typing.history")

return function(h)
    local function new_cfg(size)
        local path = vim.fn.tempname() .. ".json"
        return { history_path = path, history_size = size or 50 }, path
    end

    local function record(i)
        return {
            at = i,
            label = "test",
            correct = i,
            miss = 0,
            accuracy = 100,
            cpm = i * 10,
            max_combo = i,
        }
    end

    h.test("履歴が無いときは空になる", function()
        local cfg = new_cfg()
        h.eq(#History.load(cfg), 0, "empty")
    end)

    h.test("追記すると古い順に返る", function()
        local cfg, path = new_cfg()
        History.append(record(1), cfg)
        History.append(record(2), cfg)
        local records = History.load(cfg)
        h.eq(#records, 2, "count")
        h.eq(records[1].cpm, 10, "first")
        h.eq(records[2].cpm, 20, "last")
        os.remove(path)
    end)

    h.test("history_size を超えたら古いものから消える", function()
        local cfg, path = new_cfg(3)
        for i = 1, 5 do
            History.append(record(i), cfg)
        end
        local records = History.load(cfg)
        h.eq(#records, 3, "trimmed")
        h.eq(records[1].cpm, 30, "first kept")
        h.eq(records[3].cpm, 50, "last kept")
        os.remove(path)
    end)

    h.test("壊れたJSONでも空で復帰する", function()
        local cfg, path = new_cfg()
        local f = assert(io.open(path, "w"))
        f:write("{ not json")
        f:close()
        h.eq(#History.load(cfg), 0, "broken file")
        os.remove(path)
    end)

    h.test("cpm を持たないレコードは無視する", function()
        local cfg, path = new_cfg()
        local f = assert(io.open(path, "w"))
        f:write(vim.json.encode({ { cpm = 1 }, { bad = true } }))
        f:close()
        h.eq(#History.load(cfg), 1, "filtered")
        os.remove(path)
    end)

    h.test("壊れた項目はデフォルト値にそろえる", function()
        local cfg, path = new_cfg()
        local f = assert(io.open(path, "w"))
        f:write(vim.json.encode({ { cpm = 10, correct = "x", at = "y", accuracy = {} } }))
        f:close()
        local records = History.load(cfg)
        h.eq(#records, 1, "kept")
        h.eq(records[1].correct, 0, "correct default")
        h.eq(records[1].accuracy, 0, "accuracy default")
        h.eq(records[1].at, nil, "invalid time removed")
        os.remove(path)
    end)
end

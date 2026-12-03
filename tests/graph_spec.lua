-- スパークライン・統計のテスト
local Graph = require("nvim-typing.graph")

return function(h)
    h.test("スパークラインは最小と最大を端の段階にする", function()
        h.eq(Graph.sparkline({ 1, 2, 3 }), "▁▄█", "levels 1,2,3")
    end)

    h.test("全部同じ値なら真ん中の段階になる", function()
        h.eq(Graph.sparkline({ 5, 5, 5 }), "▄▄▄", "same values")
    end)

    h.test("空のときは空文字を返す", function()
        h.eq(Graph.sparkline({}), "", "empty")
    end)

    h.test("50件でも50文字になる", function()
        local values = {}
        for i = 1, 50 do
            values[i] = i
        end
        h.eq(#Graph.levels(values), 50, "levels")
        h.eq(vim.fn.strchars(Graph.sparkline(values)), 50, "chars")
    end)

    h.test("統計は最新・最小・最大・平均を返す", function()
        local s = Graph.stats({ 2, 4, 6 })
        h.eq(s.latest, 6, "latest")
        h.eq(s.min, 2, "min")
        h.eq(s.max, 6, "max")
        h.eq(s.avg, 4, "avg")
    end)

    h.test("3行棒グラフは上から下へ3行返す", function()
        local bars = Graph.bars({ 1, 1, 2 }, 3)
        h.eq(#bars, 3, "rows")
        h.eq(bars[1].text, "  █", "top row")
        h.eq(bars[2].text, "  █", "middle row")
        h.eq(bars[3].text, "▁▁█", "bottom row")
    end)

    h.test("全部同じ値なら真ん中の高さになる", function()
        local bars = Graph.bars({ 5, 5, 5 }, 3)
        h.eq(bars[1].text, "   ", "top empty")
        h.eq(bars[2].text, "▄▄▄", "middle half")
        h.eq(bars[3].text, "███", "bottom full")
    end)

    h.test("50件でも各段50列になる", function()
        local values = {}
        for i = 1, 50 do
            values[i] = i
        end
        for _, bar in ipairs(Graph.bars(values, 3)) do
            h.eq(vim.fn.strdisplaywidth(bar.text), 50, "display width")
            h.eq(#bar.cells, 50, "cells")
        end
    end)

    h.test("列の開始バイト位置は空白とブロックで変わる", function()
        local bars = Graph.bars({ 1, 1, 2 }, 3)
        h.eq(bars[3].starts[1], 0, "bottom first")
        h.eq(bars[3].starts[2], 3, "bottom second")
        h.eq(bars[2].starts[2], 1, "middle second after space")
    end)
end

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
end

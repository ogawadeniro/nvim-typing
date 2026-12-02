-- セッション（コンボ・ボーナス進捗）のテスト
local Session = require("nvim-typing.session")

return function(h)
    local bonus = { { 10, 1 }, { 20, 2 }, { 30, 3 } }

    h.test("コンボ0では最初のボーナスまで0/10", function()
        local s = Session.new(bonus)
        local b = s:next_bonus()
        h.eq(b.value, 0, "value")
        h.eq(b.span, 10, "span")
        h.eq(b.bonus, 1, "bonus")
    end)

    h.test("コンボ9では9/10、10で次の区間0/10になる", function()
        local s = Session.new(bonus)
        for _ = 1, 9 do
            s:record_correct()
        end
        h.eq(s:next_bonus().value, 9, "9/10")

        s:record_correct()
        local b = s:next_bonus()
        h.eq(b.value, 0, "reset to 0")
        h.eq(b.span, 10, "span 10")
        h.eq(b.bonus, 2, "next bonus 2s")
    end)

    h.test("コンボ25では次のボーナスまで5/10", function()
        local s = Session.new(bonus)
        for _ = 1, 25 do
            s:record_correct()
        end
        local b = s:next_bonus()
        h.eq(b.value, 5, "value")
        h.eq(b.span, 10, "span")
        h.eq(b.bonus, 3, "bonus")
    end)

    h.test("コンボ30でボーナス用カウントだけリセットされる", function()
        local s = Session.new(bonus)
        local last
        for _ = 1, 30 do
            last = s:record_correct()
        end
        h.eq(last, 3, "30回目のボーナスは3秒")
        h.eq(s.bonus_combo, 0, "ボーナス用カウントはリセット")
        h.eq(s.combo, 30, "コンボは伸び続ける")
        h.eq(s.max_combo, 30, "最大コンボは30")

        local b = s:next_bonus()
        h.eq(b.value, 0, "value")
        h.eq(b.span, 10, "span")
        h.eq(b.bonus, 1, "再び1秒")
    end)

    h.test("リセット後も10コンボで再び1秒もらえる", function()
        local s = Session.new(bonus)
        for _ = 1, 30 do
            s:record_correct()
        end
        local last
        for _ = 1, 10 do
            last = s:record_correct()
        end
        h.eq(last, 1, "2周目の10コンボで1秒")
        h.eq(s.combo, 40, "コンボは40まで伸びる")
        h.eq(s.bonus_combo, 10, "ボーナス用カウントは10")
    end)

    h.test("ミスしなければ最大コンボは30を超えて伸びる", function()
        local s = Session.new(bonus)
        for _ = 1, 45 do
            s:record_correct()
        end
        h.eq(s.max_combo, 45, "最大コンボ45")
        h.eq(s.combo, 45, "コンボ45")
        h.eq(s.bonus_combo, 15, "ボーナス用カウントは15")
    end)

    h.test("ミスすると最初の区間に戻る", function()
        local s = Session.new(bonus)
        for _ = 1, 12 do
            s:record_correct()
        end
        s:record_miss()
        h.eq(s.combo, 0, "コンボ0")
        h.eq(s.bonus_combo, 0, "ボーナス用カウント0")
        h.eq(s.max_combo, 12, "最大コンボは残る")
        local b = s:next_bonus()
        h.eq(b.value, 0, "value")
        h.eq(b.span, 10, "span")
    end)
end

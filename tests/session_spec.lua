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
    h.eq(s:bonus_done(), false, "not done")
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

  h.test("コンボ30で打ち止め", function()
    local s = Session.new(bonus)
    for _ = 1, 30 do
      s:record_correct()
    end
    h.eq(s:next_bonus(), nil, "no next bonus")
    h.eq(s:bonus_done(), true, "done")
  end)

  h.test("ミスすると最初の区間に戻る", function()
    local s = Session.new(bonus)
    for _ = 1, 12 do
      s:record_correct()
    end
    s:record_miss()
    local b = s:next_bonus()
    h.eq(b.value, 0, "value")
    h.eq(b.span, 10, "span")
    h.eq(s:bonus_done(), false, "not done")
  end)
end

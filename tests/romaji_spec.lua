-- ローマ字判定のテスト
local Segment = require("nvim-typing.romaji.segment")
local Matcher = require("nvim-typing.romaji.matcher")

-- 文字列を1キーずつ流し込んで最終結果を返す
local function type_string(built, keys)
  local m = Matcher.new(built.segments)
  local last = nil
  for _, c in ipairs(Segment._split_chars(keys)) do
    last = m:feed(c)
  end
  return last, m
end

local function feed_keys(built, keys)
  local m = Matcher.new(built.segments)
  local results = {}
  for _, c in ipairs(Segment._split_chars(keys)) do
    results[#results + 1] = m:feed(c)
  end
  return results, m
end

local function build_kana(text)
  return Segment.build(text, "kana")
end

return function(h)
  h.test("じゅ は ju / jyu / zyu の3通りで成功する", function()
    local built = build_kana("じゅ")
    h.eq(#built.segments, 1, "segments")
    for _, keys in ipairs({ "ju", "jyu", "zyu" }) do
      h.eq(type_string(built, keys), "complete", keys)
    end
  end)

  h.test("j の後に z を打っても zyu にはならない", function()
    local built = build_kana("じゅ")
    local results = feed_keys(built, "jz")
    h.eq(results[1], "correct", "j")
    h.eq(results[2], "miss", "z")
  end)

  h.test("し は shi / si の両方で成功する", function()
    local built = build_kana("し")
    for _, keys in ipairs({ "shi", "si" }) do
      h.eq(type_string(built, keys), "complete", keys)
    end
  end)

  h.test("ちゃ は cha / tya / cya で成功する", function()
    local built = build_kana("ちゃ")
    for _, keys in ipairs({ "cha", "tya", "cya" }) do
      h.eq(type_string(built, keys), "complete", keys)
    end
  end)

  h.test("んあ は na では成功しない", function()
    local built = build_kana("んあ")
    local results = feed_keys(built, "na")
    h.eq(results[1], "correct", "n")
    h.eq(results[2], "miss", "a")
  end)

  h.test("んあ は nna / n'a で成功する", function()
    local built = build_kana("んあ")
    h.eq(type_string(built, "nna"), "complete", "nna")
    h.eq(type_string(built, "n'a"), "complete", "n'a")
  end)

  h.test("っか は kka 必須で ka では成功しない", function()
    local built = build_kana("っか")
    h.eq(type_string(built, "ka"), "miss", "ka")
    h.eq(type_string(built, "kka"), "complete", "kka")
  end)

  h.test("っちゃ は tcha / ccha で成功する", function()
    local built = build_kana("っちゃ")
    for _, keys in ipairs({ "tcha", "ccha", "ttya" }) do
      h.eq(type_string(built, keys), "complete", keys)
    end
  end)

  h.test("カタカナもひらがなと同じ判定になる", function()
    local built = build_kana("キョウ")
    h.eq(type_string(built, "kyou"), "complete", "kyou")
  end)

  h.test("長音 ー は - で入力できる", function()
    local built = build_kana("こーひー")
    h.eq(type_string(built, "ko-hi-"), "complete", "ko-hi-")
  end)

  h.test("漢字表示＋読み入力に対応する", function()
    local built = Segment.build({ display = "今日はいい天気", reading = "きょうはいいてんき" }, "kana")
    h.eq(built.display, "今日はいい天気", "display")
    h.eq(built.reading, "きょうはいいてんき", "reading")
    local results = feed_keys(built, "kyouhaii tenki")
    local has_miss = false
    for _, r in ipairs(results) do
      if r == "miss" then
        has_miss = true
      end
    end
    h.ok(has_miss, "スペースは不正")
    h.eq(type_string(built, "kyouhaiitenki"), "complete", "reading")
  end)

  h.test("進捗と途中入力が取れる", function()
    local built = build_kana("きょう")
    local _, m = feed_keys(built, "ky")
    h.eq(m:progress(), 0, "progress")
    local partials = m:partials()
    h.eq(#partials, 1, "partials")
    h.eq(partials[1], "ky", "partial")
    m:feed("o")
    h.eq(m:progress(), 1, "きょ完了")
  end)

  h.test("英語モードは1文字ずつ判定する", function()
    local built = Segment.build("abc", "latin")
    h.eq(#built.segments, 3, "segments")
    h.eq(type_string(built, "abc"), "complete", "abc")
    h.eq(type_string(built, "abd"), "miss", "abd")
  end)

  h.test("スペースを含む英語のお題も打てる", function()
    local built = Segment.build("a b", "latin")
    h.eq(type_string(built, "a b"), "complete", "a b")
  end)
end

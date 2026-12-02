-- ヘッドレスでの動作確認: nvim --headless -u NONE --cmd "set rtp+=." -l tests/smoke.lua
local function assert_ok(cond, msg)
  if not cond then
    error("smoke test failed: " .. msg, 2)
  end
end

local cfg = require("nvim-typing.config").setup({ time_limit = 60 })

-- 日本語モードで開始
local game = require("nvim-typing.game").start(cfg, "japanese")
assert_ok(game ~= nil, "game start")
assert_ok(game.state == "menu", "menu state")
assert_ok(game.selected == 2, "japanese selected")

game:on_key(" ")
assert_ok(game.state == "ready", "ready state")
game:on_key(" ")
assert_ok(game.state == "playing", "playing state")
assert_ok(game.current ~= nil, "prompt loaded")
assert_ok(game.matcher ~= nil, "matcher loaded")

-- ガイド（代表表記）をなぞって何問かクリアする
local guard = 0
while game.session.correct < 40 and guard < 100 do
  guard = guard + 1
  local guide = game.guide
  for _, c in ipairs(require("nvim-typing.romaji.segment")._split_chars(guide)) do
    game:on_key(c)
    if game.state ~= "playing" then
      break
    end
  end
end

assert_ok(game.session.correct >= 40, "correct keys: " .. game.session.correct)
assert_ok(game.session.miss == 0, "no miss: " .. game.session.miss)
assert_ok(game.bonus_total >= 3, "bonus applied: " .. game.bonus_total)

-- ミスも記録される
local before = game.session.miss
game:on_key("!")
assert_ok(game.session.miss == before + 1, "miss counted")

-- 結果画面へ
game:finish()
assert_ok(game.state == "result", "result state")
assert_ok(game.stats.correct >= 40, "stats correct")
assert_ok(game.stats.accuracy > 0, "stats accuracy")

-- もう一度 → プレイ中、Esc → メニュー
game:on_key(" ")
assert_ok(game.state == "playing", "restart")
game:on_key("<Esc>")
assert_ok(game.state == "menu", "back to menu")

-- 英語モードに切り替えて開始
game:on_key("k")
game:on_key(" ")
assert_ok(game.state == "ready", "english ready")
game:on_key(" ")
assert_ok(game.set.id == "english", "english set: " .. tostring(game.set and game.set.id))
local guide = game.guide
for _, c in ipairs(require("nvim-typing.romaji.segment")._split_chars(guide)) do
  game:on_key(c)
end
assert_ok(game.session.correct > 0, "english correct")

game:close()
assert_ok(game.closed == true, "closed")

print("smoke test: ok")

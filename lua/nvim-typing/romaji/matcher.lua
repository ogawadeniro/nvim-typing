-- ローマ字入力のNFA判定エンジン
-- 状態 = (完了したセグメント数, 現在セグメントの打鍵途中文字列)
-- 打ったキーが受理表記のprefixにしかなり得ないときだけ受理するので、
-- 「j を打ったのに zyu が成功する」ようなことは構造的に起きないよ。
local M = {}
M.__index = M

function M.new(segments)
  return setmetatable({
    segments = segments,
    -- states[idx][partial] = true : idx個完了し、次のセグメントを partial まで打った
    states = { [0] = { [""] = true } },
  }, M)
end

-- 1キー入力して結果を返す
-- "correct" | "complete" | "miss"
function M:feed(key)
  local new = {}
  local accepted = false

  for idx, partials in pairs(self.states) do
    local seg = self.segments[idx + 1]
    if seg then
      for p in pairs(partials) do
        local np = p .. key

        -- 受理表記と完全一致 → 次のセグメントへ
        local complete = false
        for _, v in ipairs(seg.variants) do
          if v == np then
            complete = true
            break
          end
        end
        if complete then
          new[idx + 1] = new[idx + 1] or {}
          new[idx + 1][""] = true
          accepted = true
        end

        -- 受理表記の途中 → 同じセグメントで継続
        for _, v in ipairs(seg.variants) do
          if #np < #v and v:sub(1, #np) == np then
            new[idx] = new[idx] or {}
            new[idx][np] = true
            accepted = true
            break
          end
        end
      end
    end
  end

  if not accepted then
    -- ミスっても状態は保持する（打ち直し不要）
    return "miss"
  end

  self.states = new
  if self.states[#self.segments] and self.states[#self.segments][""] then
    return "complete"
  end
  return "correct"
end

-- 完了済みセグメント数（ハイライト用）
function M:progress()
  local max = 0
  for idx in pairs(self.states) do
    if idx > max then
      max = idx
    end
  end
  return max
end

-- 現在セグメントの打鍵途中文字列（表示用）
function M:partials()
  local idx = self:progress()
  local list = {}
  for p in pairs(self.states[idx] or {}) do
    if p ~= "" then
      list[#list + 1] = p
    end
  end
  table.sort(list)
  return list
end

return M

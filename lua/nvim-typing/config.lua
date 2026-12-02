-- プラグイン設定（デフォルト値とマージ）
local M = {}

local defaults = {
  -- 制限時間（秒）
  time_limit = 60,
  -- 連続成功ボーナス: { 連続成功数, 延長秒 }
  -- 最後（デフォルトは30）まで到達するとコンボがリセットされ、また1秒から狙えるよ
  bonus = { { 10, 1 }, { 20, 2 }, { 30, 3 } },
  -- ローマ字ガイドを表示するか
  show_romaji_guide = true,
  -- ミス時にお題の背景を赤くフラッシュするか / フラッシュ時間(ms)
  miss_flash = true,
  miss_flash_ms = 120,
  -- フローティングウィンドウ
  window = {
    width = 72,
    height = 14,
    border = "rounded",
  },
  -- 追加・上書きするお題セット（sets/*.lua と同じ形式）
  sets = {},
}

local current = vim.deepcopy(defaults)

function M.setup(opts)
  current = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  return current
end

function M.get()
  return current
end

function M.defaults()
  return vim.deepcopy(defaults)
end

return M

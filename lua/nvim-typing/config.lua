-- プラグイン設定（デフォルト値とマージ）
local M = {}

local defaults = {
    -- 制限時間（秒）
    time_limit = 60,
    -- 連続成功ボーナス: { 連続成功数, 延長秒 }
    -- 最後（デフォルトは90）まで到達するとボーナス用カウントがリセットされ、また1秒から狙えるよ
    -- 画面のコンボ表示と最大コンボはミスするまで伸び続ける
    bonus = { { 30, 1 }, { 60, 2 }, { 90, 3 } },
    -- ローマ字ガイドを表示するか
    show_romaji_guide = true,
    -- ミス時にお題の背景を赤くフラッシュするか / フラッシュ時間(ms)
    miss_flash = true,
    miss_flash_ms = 120,
    -- リザルト履歴の保存件数（画面には直近この件数を出すよ）
    history_size = 50,
    -- 履歴の保存先（nil なら stdpath("data")/nvim-typing/history.json）
    history_path = nil,
    -- フローティングウィンドウ
    -- 高さは全画面で統一。3行グラフを表示するので18行にしてあるよ
    window = {
        width = 72,
        height = 18,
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

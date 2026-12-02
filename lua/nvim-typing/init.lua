-- 公開API
local M = {}

-- 設定を上書きする（呼ばなくてもデフォルトで動くよ）
function M.setup(opts)
    require("nvim-typing.config").setup(opts)
end

-- ゲームを開始する。type_id を渡すとそのタイプから始まる。
function M.start(type_id)
    require("nvim-typing.game").start(require("nvim-typing.config").get(), type_id)
end

return M

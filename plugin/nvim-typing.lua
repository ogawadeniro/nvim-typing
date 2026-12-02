-- プラグイン読み込み時のフック
if vim.g.loaded_nvim_typing then
    return
end
vim.g.loaded_nvim_typing = true

vim.api.nvim_create_user_command("TypingGame", function(opts)
    local type_id = opts.args ~= "" and opts.args or nil
    require("nvim-typing").start(type_id)
end, {
    nargs = "?",
    desc = "タイピングゲームを開始する",
    complete = function(arglead)
        local cfg = require("nvim-typing.config").get()
        local sets = require("nvim-typing.sets").load(cfg)
        local out = {}
        for _, s in ipairs(sets) do
            if vim.startswith(s.id, arglead) then
                out[#out + 1] = s.id
            end
        end
        return out
    end,
})

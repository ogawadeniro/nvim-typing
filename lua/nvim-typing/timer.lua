-- vim.uv のタイマーで残り時間を管理するよ。
-- ボーナスは「締切（deadline）を後ろにずらす」ことで実現する。
local M = {}
M.__index = M

local TICK_MS = 50

function M.new(opts)
    local self = setmetatable({
        deadline = 0,
        running = false,
        on_tick = opts.on_tick,
        on_finish = opts.on_finish,
    }, M)
    self.timer = vim.uv.new_timer()
    return self
end

function M:start(limit_ms)
    self.deadline = vim.uv.hrtime() + limit_ms * 1e6
    self.running = true
    self.timer:start(
        TICK_MS,
        TICK_MS,
        vim.schedule_wrap(function()
            if not self.running then
                return
            end
            local remaining = self:remaining_ms()
            if remaining <= 0 then
                self:stop()
                self.on_finish()
            else
                self.on_tick(remaining)
            end
        end)
    )
end

-- ボーナスで締切を延長
function M:extend(ms)
    self.deadline = self.deadline + ms * 1e6
end

function M:remaining_ms()
    return math.max(0, (self.deadline - vim.uv.hrtime()) / 1e6)
end

function M:stop()
    self.running = false
    if self.timer and not self.timer:is_closing() then
        self.timer:stop()
    end
end

function M:destroy()
    self:stop()
    if self.timer and not self.timer:is_closing() then
        self.timer:close()
    end
    self.timer = nil
end

return M

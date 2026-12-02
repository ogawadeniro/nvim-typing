-- 1ゲーム分のスコア・コンボ管理
local M = {}
M.__index = M

function M.new(bonus)
    return setmetatable({
        correct = 0,
        miss = 0,
        -- ミスするまで伸び続ける連続成功数（表示・最大コンボ用）
        combo = 0,
        -- ボーナス判定用の連続成功数（最終段階でリセットされる）
        bonus_combo = 0,
        max_combo = 0,
        bonus = bonus or {},
    }, M)
end

-- 正解キーを記録し、ボーナスが発動したら延長秒を返す
-- 最後のボーナスを受け取ったら bonus_combo だけリセットして、また1秒から狙えるようにする
function M:record_correct()
    self.correct = self.correct + 1
    self.combo = self.combo + 1
    self.bonus_combo = self.bonus_combo + 1

    -- 最大コンボはミスするまで伸び続ける
    if self.combo > self.max_combo then
        self.max_combo = self.combo
    end

    for i, b in ipairs(self.bonus) do
        if self.bonus_combo == b[1] then
            local bonus = b[2]
            if i == #self.bonus then
                -- 3秒まで到達したらボーナス用カウントをリセット（次は1秒から）
                self.bonus_combo = 0
            end
            return bonus
        end
    end
    return nil
end

-- ミスを記録してコンボとボーナス進捗をリセット
function M:record_miss()
    self.miss = self.miss + 1
    self.combo = 0
    self.bonus_combo = 0
end

-- 次のボーナスまでの進捗を返す
-- value/span は今の区間で打った数と、その区間の必要数
function M:next_bonus()
    local prev = 0
    for _, b in ipairs(self.bonus) do
        if self.bonus_combo < b[1] then
            return {
                value = self.bonus_combo - prev,
                span = b[1] - prev,
                target = b[1],
                bonus = b[2],
            }
        end
        prev = b[1]
    end
    return nil
end

function M:accuracy()
    local total = self.correct + self.miss
    if total == 0 then
        return 100
    end
    return self.correct / total * 100
end

return M

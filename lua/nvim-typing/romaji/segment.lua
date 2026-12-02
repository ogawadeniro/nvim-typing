-- お題を「セグメント（表示文字＋受理ローマ字variant群）」の列に変換するよ。
-- 例: 「じゅ」→ { text = "じゅ", variants = { "ju", "zyu", "jyu" } }
local romaji = require("nvim-typing.romaji.table")

local M = {}

local KANA = romaji.kana

-- カタカナをひらがなへ変換するための文字列を起動時に組み立てる
-- （Vimのtr()はマルチバイト対応なので、UTF-8のバイト計算をせずに済む）
local KATAKANA, HIRAGANA = (function()
    local k, h = {}, {}
    for cp = 0x30A1, 0x30F6 do
        k[#k + 1] = vim.fn.nr2char(cp)
        h[#h + 1] = vim.fn.nr2char(cp - 0x60)
    end
    return table.concat(k), table.concat(h)
end)()

-- カタカナ→ひらがな（表示用の元文字列はそのまま保持する）
local function to_hiragana(s)
    return vim.fn.tr(s, KATAKANA, HIRAGANA)
end

-- UTF-8の1文字を切り出す
local function char_at(s, i)
    local b = s:byte(i)
    if not b then
        return nil, i
    end
    local len
    if b < 0x80 then
        len = 1
    elseif b < 0xE0 then
        len = 2
    elseif b < 0xF0 then
        len = 3
    else
        len = 4
    end
    return s:sub(i, i + len - 1), i + len
end

-- 文字列をUTF-8文字単位に分割
local function split_chars(s)
    local out, i = {}, 1
    while true do
        local c, ni = char_at(s, i)
        if not c then
            break
        end
        out[#out + 1] = c
        i = ni
    end
    return out
end

-- 文字列をトークン列にする（っ・ーは後段で処理）
local function tokenize(chars)
    local tokens = {}
    local i = 1
    while i <= #chars do
        local c = chars[i]
        if c == "っ" then
            tokens[#tokens + 1] = { text = c, kind = "sokuon" }
            i = i + 1
        elseif c == "ー" then
            tokens[#tokens + 1] = { text = c, kind = "long", variants = romaji.long_vowel }
            i = i + 1
        else
            local nxt = chars[i + 1]
            local two = nxt and (c .. nxt) or nil
            if two and KANA[two] then
                tokens[#tokens + 1] = { text = two, variants = KANA[two] }
                i = i + 2
            elseif KANA[c] then
                tokens[#tokens + 1] = { text = c, variants = KANA[c] }
                i = i + 1
            else
                -- 句読点・英数字などはそのまま（句読点はASCIIに読み替え）
                local mapped = romaji.punctuation[c]
                tokens[#tokens + 1] = { text = c, variants = { mapped or c } }
                i = i + 1
            end
        end
    end
    return tokens
end

-- っ を次のセグメントと結合する（っか → kka、っちゃ → tcha/ccha など）
local function merge_sokuon(tokens)
    local out, skip = {}, {}
    for i, tok in ipairs(tokens) do
        if not skip[i] then
            if tok.kind == "sokuon" then
                local nxt = tokens[i + 1]
                local first = nxt and nxt.variants and nxt.variants[1]
                if first and first:match("^[b-df-hj-np-tv-z]") then
                    local variants, seen = {}, {}
                    for _, v in ipairs(nxt.variants) do
                        -- 次の音の頭子音を重ねる。cha系は t でも通す（matcha / maccha 両対応）
                        -- xtu / ltu / xtsu / ltsu を前置する入力も受け付ける
                        local candidates = {
                            v:sub(1, 1) .. v,
                            "xtu" .. v,
                            "ltu" .. v,
                            "xtsu" .. v,
                            "ltsu" .. v,
                        }
                        if v:sub(1, 2) == "ch" then
                            candidates[#candidates + 1] = "t" .. v
                        end
                        for _, cand in ipairs(candidates) do
                            if not seen[cand] then
                                seen[cand] = true
                                variants[#variants + 1] = cand
                            end
                        end
                    end
                    out[#out + 1] = { text = tok.text .. nxt.text, variants = variants }
                    skip[i + 1] = true
                else
                    out[#out + 1] = { text = tok.text, variants = romaji.sokuon }
                end
            else
                out[#out + 1] = tok
            end
        end
    end
    return out
end

-- ん は後ろの音によって受理する表記を変える
-- （「んあ」を na で通してしまわないようにするため）
local function adjust_n(tokens)
    for i, tok in ipairs(tokens) do
        if tok.text == "ん" then
            local nxt = tokens[i + 1]
            local first = nxt and nxt.variants and nxt.variants[1]:sub(1, 1)
            if first and first:match("[aiueoy]") then
                tok.variants = { "nn", "n'", "xn" }
            else
                tok.variants = { "n", "nn", "n'", "xn" }
            end
        end
    end
    return tokens
end

-- お題1件を組み立てる
-- kind = "latin": 1文字=1セグメント
-- kind = "kana" : かな読みをセグメント化（漢字表示＋読み入力に対応）
function M.build(entry, kind)
    if kind ~= "kana" then
        local text
        if type(entry) == "table" then
            text = entry.text or entry.display or entry.reading
        else
            text = entry
        end
        text = text or ""
        local segments = {}
        for _, c in ipairs(split_chars(text)) do
            segments[#segments + 1] = { text = c, variants = { c } }
        end
        return { display = text, reading = text, segments = segments }
    end

    local display, reading
    if type(entry) == "table" then
        display = entry.display or entry.reading or entry.text
        reading = entry.reading or entry.display or entry.text
    else
        display = entry
        reading = entry
    end
    display = display or ""
    reading = reading or ""

    -- 判定はひらがなに正規化して行う（カタカナとひらがなは同じバイト長なので表示位置もずれない）
    local tokens = adjust_n(merge_sokuon(tokenize(split_chars(to_hiragana(reading)))))

    return { display = display, reading = reading, segments = tokens }
end

-- テスト用に内部関数も公開
M._split_chars = split_chars
M._to_hiragana = to_hiragana

return M

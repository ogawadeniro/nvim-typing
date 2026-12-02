# nvim-typing

Neovim 上で遊べるタイピングゲームプラグインだよ。
制限時間（デフォルト60秒）の中で、できるだけ多くの文字を正確に打ってスコアを競うよ。

## 特徴

- タイピングタイプを選択できる（英語 / 日本語 / コマンド）
- コマンドは Linux のよく使うコマンドを収録（記号も一通り出てくるよ）
- お題はタイプごとの Lua ファイルに分かれていて、追加・編集が簡単
- 日本語はローマ字入力の複数表記に対応（`じゅ` = `ju` / `jyu` / `zyu`）
- 入力中の表記に合わせてローマ字ガイドが動的に切り替わる（`ju` → `zyu` など）
- 連続成功で制限時間が延びるボーナス付き（30達成でボーナス用カウントのみリセット）
- コンボ表示と最大コンボはミスするまで伸び続ける
- 次のボーナスまでの進捗をプログレスバーで表示
- ミスした瞬間にお題の背景が赤くフラッシュ
- お題の下にローマ字ガイドを表示（設定でOFFにできる）

## 必要環境

- Neovim 0.10 以上（`vim.uv` と `vim.keymap.set` を使っているよ）

## インストール

lazy.nvim の例:

```lua
{
    dir = "~/work/develop/nvim_plugin/nvim-typing",
    cmd = "TypingGame",
    config = function()
        require("nvim-typing").setup({
            time_limit = 60,
            show_romaji_guide = true,
        })
    end,
}
```

## 使い方

```vim
:TypingGame
```

タイプを指定して始めることもできるよ:

```vim
:TypingGame japanese
```

### ゲームの流れ

1. スタートメニューでタイプを選ぶ（`j` / `k`、数字キーでもOK）
2. `<Space>` でスタート待機画面へ
3. `<Space>` でゲームスタート
4. 表示されたお題を打ち切ると次のお題が出る
5. 時間切れで結果表示。`<Space>` で同じタイプをもう一度、`<Esc>` でメニューへ

| キー | 動作 |
|---|---|
| `j` / `k` | メニューの選択 |
| `1`〜`9` | タイプを直接選択 |
| `<Space>` | 選択の決定 / 待機画面でスタート / 結果画面でもう一度 |
| `<Esc>` | 待機画面からメニュー / プレイ中断 → メニュー / メニューで終了 |

## 設定

```lua
require("nvim-typing").setup({
    -- 制限時間（秒）
    time_limit = 60,

    -- 連続成功ボーナス: { 連続成功数, 延長秒 }
    -- デフォルトは 10→+1秒, 20→+2秒, 30→+3秒
    -- 30に到達するとボーナス用カウントだけリセットされ、また10→+1秒から狙えるよ
    -- コンボ表示と最大コンボはミスするまで伸び続ける
    bonus = { { 10, 1 }, { 20, 2 }, { 30, 3 } },

    -- ローマ字ガイドの表示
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

    -- お題セットの追加・上書き（下記参照）
    sets = {},
})
```

## お題の追加・編集

お題は `lua/nvim-typing/sets/` 配下のファイルにタイプごとに分かれているよ。
ファイルを追加するだけで、メニューに新しいタイプが増える（`init.lua` の編集は不要）。

```lua
-- lua/nvim-typing/sets/english.lua
return {
    id = "english",
    label = "英語",
    order = 10,       -- メニューの並び順
    kind = "latin",   -- 1文字ずつ打つタイプ
    prompts = {
        "the quick brown fox jumps over the lazy dog",
    },
}
```

日本語は漢字表示＋かな読み入力に対応しているよ:

```lua
-- lua/nvim-typing/sets/japanese.lua
return {
    id = "japanese",
    label = "日本語",
    order = 20,
    kind = "kana",
    prompts = {
        "きょうはいいてんきですね", -- 文字列だけなら表示＝読み
        { display = "今日はいい天気ですね", reading = "きょうはいいてんきですね" },
    },
}
```

設定の `sets` で既存セットを上書きすることもできるよ:

```lua
require("nvim-typing").setup({
    sets = {
        {
            id = "english",
            label = "英語（マイお題）",
            order = 10,
            kind = "latin",
            prompts = { "hello world" },
        },
    },
})
```

## 日本語入力の判定ルール

- `じゅ` は `ju` / `jyu` / `zyu` のどれでもOK
- ただし「打ったキーの途中で別表記に化ける」ことはない
    （`j` を打った後に `z` を押しても `zyu` にはならない）
- `し` = `shi` / `si`、`ち` = `chi` / `ti` / `ci`、`つ` = `tsu` / `tu`、`ふ` = `fu` / `hu`
- `ん` は `n` / `nn` / `n'` / `xn`（後ろが母音・`y` のときは `nn` / `n'` / `xn`）
- `っ` は次の子音を重ねる（`っか` = `kka`）か、`xtu` / `ltu` / `xtsu` / `ltsu` を前置（`xtuka` など）
- ガイドは最初に代表表記を表示し、打った表記に合わせて切り替わる（`ju` → `zyu`、`n` → `nn` など）
- `ー` は `-`
- カタカナもひらがなと同じ判定

## テスト

```sh
make test
```

- `tests/run.lua`: ローマ字判定・ボーナス進捗のユニットテスト
- `tests/smoke.lua`: ゲーム1周のヘッドレス動作確認
- `tests/keys.lua`: キーマップ経由の入力確認

## 開発

インストール済みのコピーと作業ディレクトリが両方 runtimepath に入ると、
古いコードが読み込まれて変更が反映されないことがあるよ。
開発中はローカルを優先して起動してね:

```sh
make run
```

これは `nvim --cmd "set rtp^=$(CURDIR)"` と同じで、ローカルのコードが優先されるよ。
お題セットは id で重複排除しているので、メニューが二重になることもないよ。

## ライセンス

MIT

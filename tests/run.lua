-- テスト実行: nvim --headless -l tests/run.lua
package.path = "./lua/?.lua;./lua/?/init.lua;./?.lua;" .. package.path

local harness = require("tests.harness")

require("tests.romaji_spec")(harness)
require("tests.session_spec")(harness)
require("tests.history_spec")(harness)
require("tests.graph_spec")(harness)

if not harness.run() then
    os.exit(1)
end

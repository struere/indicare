-- Run from the repository root: lune run tools/tests/nuntiare_vendor.spec.luau
-- src/Nuntiare.luau is Nuntiare's src/init.luau, unmodified
-- (https://github.com/struere/nuntiare). This fails when the copy here
-- drifts from the pin in docs/nuntiare-upstream.json: change the signal in
-- Nuntiare, run its release check, then copy it over and update the pin. A tool
-- spec, not a source spec: the minified run would hash the minified copy.

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local pin = serde.decode("json", fs.readFile("docs/nuntiare-upstream.json")).upstream
local source = string.gsub(fs.readFile(pin.vendoredAs), "\r\n", "\n")
local actual = serde.hash("sha256", source)
assert(
	actual == pin.sha256,
	`{pin.vendoredAs} differs from Nuntiare {pin.version} ({pin.commit}): sha256 {actual}, pinned {pin.sha256}`
)
assert(
	type(pin.commit) == "string" and (#pin.commit == 40 or #pin.commit == 64) and string.match(pin.commit, "^%x+$") ~= nil,
	"the pin names a Nuntiare commit"
)
print(`nuntiare_vendor.spec: {pin.vendoredAs} matches the pinned Nuntiare`)

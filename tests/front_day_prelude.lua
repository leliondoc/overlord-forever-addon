-- The moving front (Fronts.CAMPAIGN). Run before a test, it opens every front when that test loads
-- Fronts.lua: the tests written before the campaign play several fronts at once, at dates of their
-- own, most of them without Campaign.lua.
--   LUA_INIT=@tests/front_day_prelude.lua lua5.1 tests/x.test.lua
-- The tests of the campaign itself (forever_campaign_*) run without it, or set CAMPAIGN back to true.
local realLoadfile = loadfile
function loadfile(path)
    if path ~= "Fronts.lua" then return realLoadfile(path) end
    local file = assert(io.open(path, "rb"))
    local source = file:read("*a")
    file:close()
    local swapped, count = source:gsub("CAMPAIGN = true", "CAMPAIGN = false")
    assert(count == 1, "front_day_prelude: CAMPAIGN = true is not found once in Fronts.lua")
    return loadstring(swapped, "@Fronts.lua")
end

-- One front per day (Fronts.ONE_FRONT_PER_DAY). Run before a test, it decides which front is
-- open when that test loads Fronts.lua: the tests written before the trial play several fronts
-- at once, at dates of their own.
--   LUA_INIT=@tests/front_day_prelude.lua lua5.1 tests/x.test.lua       every front open (trial off)
--   OVERLORD_FRONT_DAY=elwynn LUA_INIT=... lua5.1 tests/x.test.lua      the trial, that front every day
-- The tests of the trial itself (forever_front_day*) run without it, on the real calendar.
local mode = OVERLORD_FRONT_DAY or os.getenv("OVERLORD_FRONT_DAY") or "off"
local realLoadfile = loadfile
local function swap(source, old, new)
    local at, to = source:find(old, 1, true)
    assert(at and not source:find(old, to + 1, true), "front_day_prelude: not found once: " .. old)
    return source:sub(1, at - 1) .. new .. source:sub(to + 1)
end
function loadfile(path)
    if path ~= "Fronts.lua" then return realLoadfile(path) end
    local file = assert(io.open(path, "rb"))
    local source = file:read("*a")
    file:close()
    if mode == "off" then
        source = swap(source, "ONE_FRONT_PER_DAY = true", "ONE_FRONT_PER_DAY = false")
    else
        source = swap(source, "local function FrontOfSerial(serial)",
            "local function FrontOfSerial(serial) if serial then return \"" .. mode .. "\" end")
    end
    return loadstring(source, "@Fronts.lua")
end

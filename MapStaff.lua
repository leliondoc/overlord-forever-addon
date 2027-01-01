-- MapStaff.lua (3.0.0): the campaign mode of the world map (Tools). On the maps of Kalimdor and of the
-- Eastern Kingdoms, the table of the War Room (WarTable.lua makes and paints every piece) laid over
-- the whole map, in place of the line of MapCampaign.lua. Any other map: the display the player chose.
--   * The world map driver (MapMarkers.lua) calls in before the other layers: those keep clear of
--     what is painted here. No OnUpdate, no hook, nothing that takes the mouse, no network.
--   * Off until the player turns it on; nothing is made before. The lists are read every 2 s, as the War Room
--     does; WarTable.lua writes only what changed, and its revision tells when places moved.
Overlord = Overlord or {}
Overlord.MapMarkers = Overlord.MapMarkers or {}

local MM = Overlord.MapMarkers

local MAP_W, MAP_H = 1002, 668
-- The pieces have their War Room size when the map is this much of its own size (the windowed map),
-- grow with it up to BIGGEST, and never so much that two places would touch (CLOSEST).
local WINDOWED, SMALLEST, BIGGEST, CLOSEST = 0.7, 0.7, 1.35, 0.62
local READ_SEC = 2
-- While the map is being zoomed the table grows with it as it is; its words find their places again this
-- long after the last step, or as soon as the pieces are that much too big or too small.
local SETTLE_SEC, STRETCH = 0.2, 1.6
-- The map under the table: its colours multiplied by this one (a darker, warmer paper).
local WASH, EDGES = { 0.84, 0.75, 0.64 }, 0.55
local TURNS, STEP = 16, 4
-- A quiet keep or outpost further than this from its own place would say a wrong one: not drawn (the
-- map of its zone shows it). Their icons are this much smaller on the table.
local NEAR, QUIET = 40, 0.75

local panes = {}
-- pane: the one on screen, nil when nothing is. x, y, size: its sheet in the layer of the map.
local state = { readAt = 0, held = {}, taken = {} }

-- ---------------------------------------------------------------- a free place

-- Each place of the table and its words (WarTable.lua, four numbers each), and the other pins.
local function IsFree(key, x1, y1, x2, y2)
    local sheet = state.pane.sheets[1]
    local b = sheet.taken
    for i = 1, sheet.nTaken, 4 do
        if b[i] < x2 and b[i + 2] > x1 and b[i + 1] < y2 and b[i + 3] > y1 then return false end
    end
    for other, o in pairs(state.taken) do
        if other ~= key and o[1] < x2 and o[3] > x1 and o[2] < y2 and o[4] > y1 then return false end
    end
    return true
end

-- The free place nearest to x, y for a pin of that size, kept for it; nil: none so near. (Searched
-- once: what is taken is forgotten when the table changes.)
local function FreePlace(key, x, y, half)
    local b = state.taken[key]
    if b and (state.settleAt or b.x == x and b.y == y and b.half == half) then return b[1] + half, b[2] + half end
    for d = 0, NEAR, STEP do
        for turn = 1, d == 0 and 1 or TURNS do
            local a = turn * 2 * math.pi / TURNS
            local atX, atY = x + d * math.cos(a), y + d * math.sin(a)
            if IsFree(key, atX - half, atY - half, atX + half, atY + half) then
                b = b or {}
                state.taken[key] = b
                b.x, b.y, b.half = x, y, half
                b[1], b[2], b[3], b[4] = atX - half, atY - half, atX + half, atY + half
                return atX, atY
            end
        end
    end
    state.taken[key] = nil
    return nil
end

-- ---------------------------------------------------------------- the sheet

local function Build(parent, c, mapID)
    local WT = Overlord.WarTable
    local sheet = MM.NewFrame("Frame", parent)
    sheet.o, sheet.left, sheet.top = { c = c, scale = 1 }, 0, 0
    sheet.w, sheet.h, sheet.mapID = MAP_W, MAP_H, mapID
    local wash = sheet:CreateTexture(nil, "BACKGROUND")
    wash:SetAllPoints()
    wash:SetColorTexture(WASH[1], WASH[2], WASH[3])
    wash:SetBlendMode("MOD")
    WT.Fill(sheet, true)
    sheet.shade:SetAlpha(EDGES)
    return { sheets = { sheet }, marks = {}, nMarks = 0 }
end

-- The sheet over the whole map: its scale is the size of the pieces, the map's own goes in o.scale.
-- false: the map is not anchored yet.
local function Lay(pane, canvas, parent, iconScale, zooming)
    local sheet = pane.sheets[1]
    local cw, ch = canvas:GetWidth(), canvas:GetHeight()
    local x, y = MM:GetWorldMapOverlayPoint(canvas, parent, 0, 0)
    if not x then return false end
    local ratio, cs, ps = 1, canvas:GetEffectiveScale(), parent:GetEffectiveScale()
    if cs and cs > 0 and ps and ps > 0 then ratio = cs / ps end
    local unit = cw * ratio / MAP_W
    local size = math.max(SMALLEST, math.min(BIGGEST, unit / WINDOWED)) * iconScale
    size = math.min(size, unit / CLOSEST)
    if zooming then
        local kept = unit / sheet.o.scale
        if kept < size * STRETCH and kept > size / STRETCH then
            sheet:SetScale(kept)
            sheet:SetPoint("TOPLEFT", parent, "TOPLEFT", x / kept, y / kept)
            state.x, state.y, state.size, state.settleAt = x, y, kept, GetTime() + SETTLE_SEC
            return true
        end
    end
    state.settleAt = nil
    if sheet:GetParent() ~= parent then sheet:SetParent(parent) end
    sheet:SetFrameStrata(parent:GetFrameStrata())
    sheet:SetFrameLevel((parent:GetFrameLevel() or 0) + 1)
    sheet.o.scale = unit / size
    sheet.w, sheet.h = MAP_W * sheet.o.scale, ch * ratio / size
    sheet:SetScale(size)
    sheet:SetSize(sheet.w, sheet.h)
    sheet:ClearAllPoints()
    sheet:SetPoint("TOPLEFT", parent, "TOPLEFT", x / size, y / size)
    Overlord.WarTable.Lay(sheet)
    state.x, state.y, state.size, state.laidAt = x, y, size, GetTime()
    sheet:Show()
    return true
end

-- ---------------------------------------------------------------- the lists

-- The captures under way the table shows: the sites of this continent and the points of the fronts.
local function Captures(now, c)
    for _, list in ipairs({ now.threats, now.chances }) do
        for i = #list, 1, -1 do
            local d = list[i]
            if d.kind == "site" and Overlord:GetMapContinent(d.site.mapID) ~= c then table.remove(list, i) end
        end
    end
    return now
end

local function NoteMarks(pane)
    wipe(state.held)
    for _, mark in ipairs(pane.marks) do
        if mark:IsShown() then state.held[mark.data.siteKey] = true end
    end
end

-- ---------------------------------------------------------------- hover

local function HideTip()
    if state.tipOwner and GameTooltip:GetOwner() == state.tipOwner then GameTooltip:Hide() end
    state.tipOwner = nil
end

-- The War Room's own words.
local function ShowTip(at)
    if at.data then
        Overlord.WarRoom:ShowNowTooltip(at, at.data)
    elseif type(at.key) == "number" then
        Overlord.WarTable.CityTip(at)
    elseif at.row then
        Overlord.WarRoom:ShowVictoryTooltip(at, at.row)
    end
    state.tipOwner = at
end

-- 20 Hz with the map open. Found from the place of the cursor: the clicks stay the map's own, and a
-- tooltip already shown is never replaced.
function MM:UpdateStaffHover()
    local pane, hovered = state.pane, nil
    if not pane then return end
    local sheet = pane.sheets[1]
    local parent = sheet:GetParent()
    local viewport = parent and parent:GetParent()
    if viewport and viewport:IsVisible() and viewport:IsMouseOver() then
        local left, top, scale = sheet:GetLeft(), sheet:GetTop(), sheet:GetEffectiveScale()
        if left and top and scale and scale > 0 then
            local cx, cy = GetCursorPosition()
            local x, y = cx / scale - left, top - cy / scale
            if x == state.cursorX and y == state.cursorY and state.cursorRevision == state.revision then return end
            state.cursorX, state.cursorY, state.cursorRevision = x, y, state.revision
            local best = math.huge
            for _, pin in ipairs(sheet.places) do
                if pin:IsShown() then
                    local d, r = (x - pin.x) ^ 2 + (y - pin.y) ^ 2, pin.reach or 16
                    if d <= r * r and d < best then best, hovered = d, pin end
                end
            end
            for _, mark in ipairs(pane.marks) do
                if mark:IsShown() then
                    local d = (x - mark.atX) ^ 2 + (y - mark.atY) ^ 2
                    if d <= 196 and d < best then best, hovered = d, mark end
                end
            end
        end
    end
    if hovered == state.hover then return end
    state.hover = hovered
    HideTip()
    if hovered and not GameTooltip:IsShown() then ShowTip(hovered) end
end

-- ---------------------------------------------------------------- called by the map driver

-- While it is on screen: no line of MapCampaign.lua, no emblem of the fronts.
function MM:IsStaffShown()
    return state.pane ~= nil
end

-- true: it was on screen (the other layers are to be drawn again).
function MM:HideStaff()
    local pane = state.pane
    if not pane then return false end
    HideTip()
    pane.sheets[1]:Hide()
    state.pane, state.rows, state.now, state.key, state.hover = nil, nil, nil, nil, nil
    state.revision, state.settleAt = nil, nil
    wipe(state.held)
    wipe(state.taken)
    return true
end

-- A keep or an outpost the table already shows, or with no room near its place: no pin of its own.
function MM:StaffHolds(siteKey)
    return state.held[siteKey] == true
end

-- The size of the quiet keeps and outposts.
function MM:StaffPinSize(size)
    return state.pane and size * QUIET or size
end

-- Where a pin of another layer stands: its own place, or just beside what the table shows there.
function MM:StaffClear(key, ox, oy, size)
    if not state.pane or not ox or not oy then return ox, oy end
    local x, y = FreePlace(key, (ox - state.x) / state.size, (state.y - oy) / state.size, size / 2 / state.size)
    if not x then
        state.held[key] = true
        return nil
    end
    return x * state.size + state.x, state.y - y * state.size
end

local function WantedOn(self, mapID)
    local fronts = Overlord.Fronts
    if not mapID or Overlord.InstanceSuspended or not Overlord.IsInitialized or not fronts or not fronts.CAMPAIGN
        or not (Overlord.Campaign and Overlord.WarTable and Overlord.WarRoom)
        or not self:IsCampaignMapOn() then
        return nil
    end
    return mapID == self:ResolveEKMapID() and "EK" or mapID == self:ResolveKalimdorMapID() and "K" or nil
end

-- true: what the other layers keep clear of changed, they are to be drawn again.
function MM:RefreshStaff(mapID, layoutChanged)
    local config = OverlordDB and OverlordDB.config
    if not state.pane and not (config and config.mapStaff) then return false end
    local c, WT = WantedOn(self, mapID), Overlord.WarTable
    -- (nil while the week or the ruleset is not sure: nothing is guessed.)
    local key = c and Overlord.Campaign:Key(c)
    if not key then return self:HideStaff() end
    local canvas, parent = self:GetWorldMapCanvas()
    local cw, ch = canvas and canvas:GetWidth(), canvas and canvas:GetHeight()
    if not parent or not cw or cw <= 0 or not ch or ch <= 0 then return self:HideStaff() end
    local pane, iconScale = panes[c], self.GetMapIconScale()
    local laid = not pane or state.pane ~= pane or pane.sheets[1]:GetParent() ~= parent
        or state.iconScale ~= iconScale or state.settleAt ~= nil and not layoutChanged and GetTime() >= state.settleAt
    if layoutChanged and not laid then
        if not Lay(pane, canvas, parent, iconScale, true) then return self:HideStaff() end
        laid = state.settleAt == nil
    end
    if not laid and key == state.key and GetTime() < state.readAt then
        -- (The clock of a siege, second by second.)
        local second = math.floor(Overlord.ServerNow())
        if second ~= state.second then
            state.second = second
            WT:Tick(pane)
        end
        return false
    end
    if state.pane ~= pane then self:HideStaff() end
    if not pane then
        pane = Build(parent, c, mapID)
        panes[c] = pane
    end
    if laid and not (layoutChanged and state.laidAt == GetTime()) and not Lay(pane, canvas, parent, iconScale) then
        pane.sheets[1]:Hide()
        state.pane = pane
        return self:HideStaff()
    end
    state.pane, state.iconScale = pane, iconScale
    if not state.rows or key ~= state.key or GetTime() >= state.readAt then
        state.readAt, state.key = GetTime() + READ_SEC, key
        state.rows, state.now = Overlord.WarRoom:BuildVictoryRows(), Captures(Overlord.WarRoom:BuildNow(true), c)
    end
    while #pane.marks < #state.now.threats + #state.now.chances do
        pane.marks[#pane.marks + 1] = WT.NewMark(pane.sheets[1], true)
    end
    WT:Paint(pane, state.rows, state.now)
    local moved = state.revision ~= pane.sheets[1].revision
    if moved then
        state.revision = pane.sheets[1].revision
        wipe(state.taken)
        NoteMarks(pane)
    end
    -- (A tooltip on screen says the new words at once.)
    if laid then
        HideTip()
        state.hover = nil
    elseif state.tipOwner and state.tipOwner == state.hover and GameTooltip:GetOwner() == state.tipOwner then
        if state.hover:IsShown() then ShowTip(state.hover) else HideTip() end
    end
    return moved
end

-- (/ov perf mem: this file's own tables.)
Overlord.MemoryParts = Overlord.MemoryParts or {}
Overlord.MemoryParts["MapStaff.lua"] = function() return { panes = panes, state = state } end

-- Lootwright Map.lua: world map pins: the hunted item's icon, round, on a light disc with a dark rim
-- (brass for the clicked mob, green for farm spawns; user's choice "D3", docs/design-brief/pins). Two sets:
--   the selected mob's spawns (click a mob row; "Clear pins" removes them), and
--   farm pins: every mob that drops something on the farm list (single items and materials still
--   needed), kept up to date as the list and bags change. /if farmpins turns them off.
-- Same mechanism as HereBeDragons-Pins (used by Questie on this client): a Lua-built pin pool
-- registered in WorldMapFrame.pinPools plus a MapCanvas data provider. No XML template needed.
-- With the option "Shaded areas instead of pins" the spawns are drawn as one shaded area instead of pins: spawns
-- within AREA_YARDS of each other merge, like quest areas (Map.AreaCells: a grid of squares, one flat colour).
-- MinimapPins.lua draws the same lists on the minimap.

local _, ns = ...
local Map = {}
ns.Map = Map

local TEMPLATE = "LootwrightWorldMapPin"
local DISC_TARGET = ns.Theme.MEDIA .. "disc_target" -- light brass disc, clicked mob (via MEDIA so package.py ships it)
local DISC_FARM = ns.Theme.MEDIA .. "disc_farm"     -- light green disc, farm spawns
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- the game's own circle mask
local FALLBACK_ICON = 134400 -- question mark, when the item has no icon yet

local pins = {}   -- { { mapId, x, y }, ... } for the current mob
local mob         -- the mob row table the pins belong to
local mobItem     -- the item searched when that mob was clicked (its icon goes in the pins)
local farmPins = {} -- { { mapId, x, y, mob = { name, minLevel, maxLevel, farmItems } }, ... }
local provider

Map.AREA_YARDS = 50 -- a spawn shades everything within this many yards; spawns closer than twice this merge
local CELL_YARDS = 20    -- the shaded area is built from squares this wide
local ICON_EVERY = 5       -- item pictures (3 x 3 squares = 60 yards) sit at least 5 squares (100 yards) apart

-- The pin lists, for the minimap: the clicked mob's spawns, the farm spawns, and the clicked item.
function Map.Lists() return pins, farmPins, mobItem end

function Map.AreaMode() return LootwrightDB.mapArea == true end

-- How many yards a map is wide and tall: the distance between its corners in world coordinates
-- (a distance, so it doesn't matter which axis the game calls x). nil if the game can't say.
local yardCache = {}
function Map.MapYards(mapId)
    local c = yardCache[mapId]
    if c == nil then
        local ok, w, h = pcall(function()
            local function at(x, y)
                local _, v = C_Map.GetWorldPosFromMapPos(mapId, CreateVector2D(x, y))
                return v:GetXY()
            end
            local ax, ay = at(0, 0)
            local bx, by = at(1, 0)
            local cx, cy = at(0, 1)
            return math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2), math.sqrt((cx - ax) ^ 2 + (cy - ay) ^ 2)
        end)
        c = (ok and w and h and w > 0 and h > 0) and { w, h } or false
        yardCache[mapId] = c
    end
    if c then return c[1], c[2] end
end

-- The shaded area as squares: { { mapId, x, y (centre, 0..1), w, h (yards), farm = true/false, edge = true on the
-- rim (drawn fainter, so the edge fades), src = the spawns shading it, icon/tc = its slice of the item picture }, ... }.
-- icon = itemId and tc = its slice of the picture.
-- Every square whose centre is within AREA_YARDS of a spawn, once, so overlapping spawns make one flat patch.
local areaCache = {}
-- small = the minimap's version: a 20-yard radius and 8-yard squares, since the minimap only shows about 66 yards.
function Map.AreaCells(small)
    local key = small and "s" or "w"
    local ac = areaCache[key]
    if ac and ac.pins == pins and ac.farm == farmPins then return ac.cells end
    local r, CELL_YARDS = Map.AREA_YARDS, CELL_YARDS
    if small then r, CELL_YARDS = 20, 8 end
    local cells, seen = {}, {}
    local function add(list, farm)
        for _, p in ipairs(list) do
            local w, h = Map.MapYards(p.mapId)
            if w and #cells < (small and 12000 or 3000) then
                local px, py = p.x * w, p.y * h
                for i = math.floor((px - r) / CELL_YARDS), math.floor((px + r) / CELL_YARDS) do
                    for j = math.floor((py - r) / CELL_YARDS), math.floor((py + r) / CELL_YARDS) do
                        local cx, cy = (i + 0.5) * CELL_YARDS, (j + 0.5) * CELL_YARDS
                        local key = p.mapId .. ":" .. i .. ":" .. j .. (farm and "f" or "t")
                        if (cx - px) ^ 2 + (cy - py) ^ 2 <= r * r then
                            local c = seen[key]
                            if not c then
                                c = { mapId = p.mapId, x = cx / w, y = cy / h, w = CELL_YARDS, h = CELL_YARDS, farm = farm,
                                    yardsW = w, yardsH = h, src = {}, i = i, j = j, cx = cx, cy = cy }
                                seen[key] = c
                                cells[#cells + 1] = c
                            end
                            c.src[#c.src + 1] = p -- the spawns that shade this square, for its tooltip and click
                        end
                    end
                end
            end
        end
    end
    add(farmPins, true)
    add(pins, false)
    -- Rim squares, then item pictures: every square shows its own slice of the icon.
    for _, c in ipairs(cells) do
        local suffix = c.farm and "f" or "t"
        for di = -1, 1 do
            for dj = -1, 1 do
                if not seen[c.mapId .. ":" .. (c.i + di) .. ":" .. (c.j + dj) .. suffix] then c.edge = true end
            end
        end
    end
    -- Depth: 1 on the rim, 2 one square in, and so on. The pictures go on the deepest squares (the darkest, most
    -- solid part of the area), at least ICON_EVERY squares apart, so a thin bridge between areas never gets one.
    local function at(c, di, dj) return seen[c.mapId .. ":" .. (c.i + di) .. ":" .. (c.j + dj) .. (c.farm and "f" or "t")] end
    local queue, head = {}, 1
    for _, c in ipairs(cells) do
        if c.edge then c.depth = 1; queue[#queue + 1] = c end
    end
    while queue[head] do
        local q = queue[head]
        head = head + 1
        for di = -1, 1 do
            for dj = -1, 1 do
                local n = at(q, di, dj)
                if n and not n.depth then n.depth = q.depth + 1; queue[#queue + 1] = n end
            end
        end
    end
    -- Score = depth plus the depths around it: the middle of a flat core scores higher than its corner, so the
    -- picture sits in the centre of the solid part.
    for _, c in ipairs(cells) do
        c.score = c.depth or 0
        for di = -1, 1 do
            for dj = -1, 1 do
                local n = (di ~= 0 or dj ~= 0) and at(c, di, dj)
                if n then c.score = c.score + (n.depth or 0) end
            end
        end
    end
    local function stamp(c, id) -- the 3 x 3 squares around c show the item picture (squares outside the area don't exist)
        for da = -1, 1 do
            for db = -1, 1 do
                local q = at(c, da, db)
                if q then
                    local u, v, d = (da + 1) / 3, (db + 1) / 3, 1 / 3
                    q.icon = id
                    -- the icon's own border is trimmed (0.08..0.92)
                    q.tc = { 0.08 + u * 0.84, 0.08 + (u + d) * 0.84, 0.08 + v * 0.84, 0.08 + (v + d) * 0.84 }
                end
            end
        end
    end
    local function itemOf(c) return c.farm and c.src[1].itemId or mobItem end
    local function byScore(x, y)
        if x.score ~= y.score then return x.score > y.score end
        return x.i * 100003 + x.j < y.i * 100003 + y.j -- same order every rebuild
    end
    local order, picks = {}, {}
    for _, c in ipairs(cells) do
        if c.depth and c.depth >= 2 then order[#order + 1] = c end -- depth 2 has all 8 neighbours, so a whole picture fits
    end
    table.sort(order, byScore)
    for _, c in ipairs(order) do
        local near
        for _, p in ipairs(picks) do
            if p.mapId == c.mapId and p.farm == c.farm and math.max(math.abs(p.i - c.i), math.abs(p.j - c.j)) < ICON_EVERY then
                near = true
                break
            end
        end
        if itemOf(c) and not near then picks[#picks + 1] = c; stamp(c, itemOf(c)) end
    end
    -- A small area with no core (all rim) still gets one picture, cut off at its edge.
    local byScoreAll = {}
    for _, c in ipairs(cells) do byScoreAll[#byScoreAll + 1] = c end
    table.sort(byScoreAll, byScore)
    for _, c in ipairs(byScoreAll) do
        if not c.comp then
            local comp, q, h, has = {}, { c }, 1, false
            c.comp = comp
            while q[h] do
                local x = q[h]
                h = h + 1
                has = has or x.icon ~= nil
                for di = -1, 1 do
                    for dj = -1, 1 do
                        local n = at(x, di, dj)
                        if n and not n.comp then n.comp = comp; q[#q + 1] = n end
                    end
                end
            end
            if not has and itemOf(c) then stamp(c, itemOf(c)) end -- c is the component's best-scoring square
        end
    end
    areaCache[key] = { pins = pins, farm = farmPins, cells = cells }
    return cells
end

local missing  -- defined with the farm pins below; the tooltip uses it too

-- Tooltip for a square of the shaded area: the mobs that shade it and the farm items they drop.
function Map.AreaTooltip(owner, cell)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local names, seenName, ids, seenId = {}, {}, {}, {}
    local function addMob(name, minLevel, maxLevel)
        if name and not seenName[name] then
            seenName[name] = true
            names[#names + 1] = { name, minLevel, maxLevel }
        end
    end
    for _, sp in ipairs(cell.src) do
        local m = sp.mob or mob
        if m then
            if m.group then
                for _, g in ipairs(m.group) do addMob(g.name, g.minLevel, g.maxLevel) end
            else
                addMob(m.name, m.minLevel, m.maxLevel)
            end
            for _, id in ipairs(m.farmIds or {}) do
                if not seenId[id] then seenId[id] = true; ids[#ids + 1] = id end
            end
        end
        if not sp.mob and mobItem and not seenId[mobItem] then seenId[mobItem] = true; ids[#ids + 1] = mobItem end
    end
    GameTooltip:AddLine(#names == 1 and names[1][1] or (#names .. " mobs here"))
    for i, n in ipairs(names) do
        if i > 8 then GameTooltip:AddLine("+" .. (#names - 8) .. " more", 0.7, 0.7, 0.7) break end
        if #names > 1 then GameTooltip:AddDoubleLine(n[1], "L" .. ns.LevelText(n[2], n[3]), 1, 1, 1, 0.8, 0.8, 0.8) end
    end
    for _, id in ipairs(ids) do
        local left = missing(id)
        GameTooltip:AddLine("|T" .. (C_Item.GetItemIconByID(id) or FALLBACK_ICON) .. ":0|t " .. (ns.Data.ItemName(id) or ("item " .. id))
            .. (left > 0 and ("  |cffaaaaaa(need " .. left .. ")|r") or ""), 0.25, 1, 0.25)
    end
    GameTooltip:AddLine("Click: set waypoint", 0.2, 1, 0.6)
    GameTooltip:Show()
end

local pinMixin -- built on first use, once MapCanvasPinMixin is surely loaded


local function setup()
    if provider then return true end
    if not WorldMapFrame and C_AddOns and C_AddOns.LoadAddOn then C_AddOns.LoadAddOn("Blizzard_WorldMap") end
    if not (WorldMapFrame and WorldMapFrame.pinPools and MapCanvasDataProviderMixin and MapCanvasPinMixin) then
        return false
    end

    pinMixin = CreateFromMixins(MapCanvasPinMixin)
    function pinMixin:OnLoad()
        self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI")
        self:SetScalingLimits(1, 1.0, 1.2)
    end
    -- Area pins are as big as their yards on the map, so they grow with the zoom; pins keep their size.
    local baseApplyScale = pinMixin.ApplyCurrentScale
    function pinMixin:ApplyCurrentScale()
        if self.area then self:SetScale(1) elseif baseApplyScale then baseApplyScale(self) end
    end
    function pinMixin:OnAcquired(p, m)
        self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI")
        self:SetPosition(p.x, p.y)
        self.point, self.mob = p, m
        self.area = p.yardsW ~= nil -- a square of the shaded area (Map.AreaCells)
        self.blob:SetShown(self.area)
        self.disc:SetShown(not self.area)
        self.icon:SetShown(not self.area)
        if self.area then
            local canvas = WorldMapFrame:GetCanvas()
            self:SetSize(p.w / p.yardsW * canvas:GetWidth(), p.h / p.yardsH * canvas:GetHeight()) -- exact size: overlaps would draw dark lines
            local a = p.edge and 0.5 or 1 -- the rim is half as strong, so the edge fades out
            if p.farm then self.blob:SetColorTexture(0.2, 0.21, 0.23, 0.55 * a) else self.blob:SetColorTexture(0.24, 0.21, 0.16, 0.55 * a) end
            if self.mask and self.maskOn then self.icon:RemoveMaskTexture(self.mask); self.maskOn = false end -- a square slice, not a round icon
            self.icon:SetShown(p.icon ~= nil)
            if p.icon then
                self.icon:ClearAllPoints()
                self.icon:SetAllPoints(self)
                self.icon:SetTexture(C_Item.GetItemIconByID(p.icon) or FALLBACK_ICON)
                self.icon:SetTexCoord(p.tc[1], p.tc[2], p.tc[3], p.tc[4])
                self.icon:SetAlpha(0.7 * a)
            end
            self.badge:Hide()
            self.countText:Hide()
            self:ApplyCurrentScale()
            return
        end
        self:ApplyCurrentScale()
        self.icon:SetAlpha(1)
        self.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if self.mask and not self.maskOn then self.icon:AddMaskTexture(self.mask); self.maskOn = true end
        -- Farm pins are smaller; a group shows how many spawns it holds. The item icon fills the
        -- disc underneath, the item icon on top (round, 40/64 of the pin; square 34/64 without a mask).
        local size = p.small and 12 or 14
        self:SetSize(size, size)
        self.disc:SetTexture(p.small and DISC_FARM or DISC_TARGET)
        local inset = size * (self.mask and 12 or 15) / 64
        self.icon:ClearAllPoints()
        self.icon:SetPoint("TOPLEFT", self, "TOPLEFT", inset, -inset)
        self.icon:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -inset, inset)
        local itemId = p.itemId or (not p.small and mobItem) or nil
        self.icon:SetTexture(itemId and C_Item.GetItemIconByID(itemId) or FALLBACK_ICON)
        if p.extra and p.extra > 0 then
            self.badge:SetText("+" .. p.extra)
            self.badge:Show()
        else
            self.badge:Hide()
        end
        if p.count and p.count > 1 then
            self.countText:SetText(p.count)
            self.countText:Show()
        else
            self.countText:Hide()
        end
    end
    -- Click: set the game's own waypoint (arrow + distance) on this spawn.
    function pinMixin:OnMouseDown(button)
        if button ~= "LeftButton" or not self.point then return end
        local pt, m = self.point, self.mob
        if self.area then -- a square of the shaded area: the waypoint goes to the nearest spawn that shades it
            local cell, best = pt, nil
            for _, sp in ipairs(cell.src) do
                local d = (sp.x - cell.x) ^ 2 + (sp.y - cell.y) ^ 2
                if not best or d < best then pt, m, best = sp, sp.mob or mob, d end
            end
        end
        Map.SetWaypoint(pt, m)
    end
    function pinMixin:OnReleased() self.mob = nil end
    -- The map canvas owns OnEnter/OnLeave and calls these instead.
    function pinMixin:OnMouseEnter()
        if self.area then return Map.AreaTooltip(self, self.point) end
        local m = self.mob
        if not m then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if m.group then
            -- A group of farm spawns: each mob kind with its spawn count here.
            GameTooltip:AddLine(m.count .. " spawns here")
            for _, g in ipairs(m.group) do
                GameTooltip:AddDoubleLine(g.name .. (g.count > 1 and (" x" .. g.count) or ""),
                    "L" .. ns.LevelText(g.minLevel, g.maxLevel), 1, 1, 1, 0.8, 0.8, 0.8)
            end
        else
            GameTooltip:AddLine(m.name)
            GameTooltip:AddLine("Level " .. ns.LevelText(m.minLevel, m.maxLevel), 1, 1, 1)
        end
        for _, id in ipairs(m.farmIds or {}) do
            local icon = C_Item.GetItemIconByID(id) or FALLBACK_ICON
            local left = missing(id)
            GameTooltip:AddLine("|T" .. icon .. ":0|t " .. (ns.Data.ItemName(id) or ("item " .. id))
                .. (left > 0 and ("  |cffaaaaaa(need " .. left .. ")|r") or ""), 0.25, 1, 0.25)
        end
        GameTooltip:AddLine("Click: set waypoint", 0.2, 1, 0.6)
        GameTooltip:Show()
    end
    function pinMixin:OnMouseLeave() GameTooltip:Hide() end
    pinMixin.SetPassThroughButtons = function() end -- avoids an in-combat error (as in HereBeDragons)

    local pool
    if CreateUnsecuredRegionPoolInstance then
        pool = CreateUnsecuredRegionPoolInstance(TEMPLATE)
    else
        pool = CreateFramePool("FRAME")
    end
    pool.parent = WorldMapFrame:GetCanvas()
    pool.createFunc = function()
        local f = CreateFrame("Frame", nil, WorldMapFrame:GetCanvas())
        f:SetSize(14, 14)
        f.blob = f:CreateTexture(nil, "BACKGROUND")
        f.blob:SetAllPoints()
        if f.blob.SetSnapToPixelGrid then f.blob:SetSnapToPixelGrid(false); f.blob:SetTexelSnappingBias(0) end -- no seams between squares
        f.blob:Hide()
        f.disc = f:CreateTexture(nil, "ARTWORK")
        f.disc:SetAllPoints()
        f.icon = f:CreateTexture(nil, "OVERLAY")
        f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trim the icon's own border
        if f.icon.SetSnapToPixelGrid then f.icon:SetSnapToPixelGrid(false); f.icon:SetTexelSnappingBias(0) end
        -- Round icon via a mask texture; if this client lacks masks, the icon stays square (smaller).
        if f.CreateMaskTexture then
            local ok, mask = pcall(f.CreateMaskTexture, f)
            if ok and mask then
                mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(f.icon)
                f.icon:AddMaskTexture(mask)
                f.mask = mask
                f.maskOn = true
            end
        end

        -- The spawn count sits right of the pin, not on top of the icon.
        f.countText = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        f.countText:SetPoint("LEFT", f, "RIGHT", 1, 0)
        f.countText:Hide()
        -- "+N" at the top-left edge: more farm items drop here than the one in the icon.
        f.badge = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        f.badge:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", 4, -4)
        f.badge:SetTextColor(0.941, 0.835, 0.549)
        f.badge:Hide()
        f:EnableMouse(true) -- hover goes through pinMixin:OnMouseEnter/Leave; the map asserts on own OnEnter scripts
        -- OnMouseDown as a script is fine (RareScanner's pins do the same on this client).
        f:SetScript("OnMouseDown", function(self, button) self:OnMouseDown(button) end)
        return Mixin(f, pinMixin)
    end
    pool.resetFunc = function(_, pin)
        pin:Hide()
        pin:ClearAllPoints()
        pin:OnReleased()
        pin.pinTemplate = nil
        pin.owningMap = nil
    end
    pool.creationFunc = pool.createFunc -- pre-11.x names
    pool.resetterFunc = pool.resetFunc
    WorldMapFrame.pinPools[TEMPLATE] = pool

    provider = CreateFromMixins(MapCanvasDataProviderMixin)
    function provider:RemoveAllData()
        self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
    end
    function provider:RefreshAllData()
        self:RemoveAllData()
        if LootwrightDB.mapPins == false then return end -- hidden with the map checkbox or Options
        local mapId = self:GetMap():GetMapID()
        if Map.AreaMode() then
            for _, c in ipairs(Map.AreaCells()) do
                if c.mapId == mapId then self:GetMap():AcquirePin(TEMPLATE, c) end
            end
            return
        end
        for _, p in ipairs(pins) do
            if p.mapId == mapId then self:GetMap():AcquirePin(TEMPLATE, p, mob) end
        end
        for _, p in ipairs(farmPins) do
            if p.mapId == mapId then self:GetMap():AcquirePin(TEMPLATE, p, p.mob) end
        end
    end
    WorldMapFrame:AddDataProvider(provider)

    -- A "Lootwright" checkbox in the map's bottom-right corner (left of the help button; bottom-left
    -- held other addons' cursor coordinates) shows or hides our pins.
    local host = WorldMapFrame.ScrollContainer or WorldMapFrame
    local cb = CreateFrame("CheckButton", "LootwrightMapToggle", host, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -40, 4)
    cb:SetFrameLevel(host:GetFrameLevel() + 20)
    local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("RIGHT", cb, "LEFT", 0, 1)
    label:SetText("Lootwright")
    cb:SetChecked(LootwrightDB.mapPins ~= false)
    cb:SetScript("OnClick", function(self)
        LootwrightDB.mapPins = self:GetChecked() and true or false
        provider:RefreshAllData()
    end)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Show Lootwright's pins on the map")
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cb:SetShown(LootwrightDB.mapToggle ~= false)
    Map.toggle = cb
    return true
end

-- Show pins for one mob (a row from Data.GetSources) and open the world map on its main zone.
function Map.ShowMob(m, itemId)
    if InCombatLockdown() then ns.say("Map pins can't be changed in combat."); return end
    if not setup() then ns.say("The world map isn't available."); return end
    local list, mainMap = ns.Data.GetSpawns(m.npcId)
    if #list == 0 then
        ns.say("No map positions for " .. m.name .. " (it may only spawn inside an instance).")
        return
    end
    pins, mob, mobItem = list, m, itemId
    if OpenWorldMap then
        OpenWorldMap(mainMap)
    else
        ShowUIPanel(WorldMapFrame)
        WorldMapFrame:SetMapID(mainMap)
    end
    provider:RefreshAllData()
end

-- Our own arrow (Forever shows no arrow for the game's waypoint), plus the game's map marker when
-- available (same calls RareScanner uses). p = { mapId, x, y } (0..1).
function Map.SetWaypoint(p, m)
    if LootwrightDB.arrow ~= false then ns.Arrow.Set(p, m and m.name) end
    if C_Map.SetUserWaypoint and UiMapPoint and C_SuperTrack
        and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(p.mapId)) then
        pcall(function()
            C_Map.ClearUserWaypoint()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(p.mapId, p.x, p.y))
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end)
    end
    ns.say(string.format("Waypoint set: %s at %.1f, %.1f", m and m.name or "spawn", p.x * 100, p.y * 100))
end

-- Redraws the world map pins (after an option changed).
function Map.Refresh()
    -- Only while the map is open: its zoom data isn't set up before that, and it redraws everything when it opens.
    if provider and WorldMapFrame and WorldMapFrame:IsShown() then provider:RefreshAllData() end
end

function Map.Clear()
    pins, mob, mobItem = {}, nil, nil
    if provider then provider:RemoveAllData() end
end

----------------------------------------------------------------------
-- Farm pins
----------------------------------------------------------------------
local srcCache, spawnCache = {}, {} -- per item / per NPC; the data doesn't change in a session

-- How many of an item you still need (0 for endless items or when you have enough).
missing = function(itemId)
    return math.max(0, (ns.Farm.Need(itemId) or 0) - ns.Farm.Have(itemId))
end
local GROUP_CELL = 0.04             -- farm spawns closer than 4% of the map share one pin
local farmSig                       -- the wanted-items set the pins were built for

local function isFriendly(f)
    local fac = UnitFactionGroup("player")
    local k = (fac == "Alliance" and "A") or (fac == "Horde" and "H") or nil
    return k ~= nil and type(f) == "string" and f:find(k, 1, true) ~= nil
end

-- Rebuilds the farm pins if the wanted items changed (cheap to call often). force = rebuild anyway.
function Map.RefreshFarmPins(force)
    if not ns.Data.Available() then return end
    local wanted = LootwrightDB.farmPins ~= false and ns.Farm.WantedItems() or {}
    local ids = {}
    for id in pairs(wanted) do ids[#ids + 1] = id end
    table.sort(ids)
    local sig = table.concat(ids, ",")
    if sig == farmSig and not force then return end
    farmSig = sig

    local byNpc = {} -- npcId -> { mob = row, items = { names } }
    for _, id in ipairs(ids) do
        local src = srcCache[id]
        if not src then
            local ok, s = pcall(ns.Data.GetSources, id)
            src = ok and s or { mobs = {} }
            srcCache[id] = src
        end
        for _, m in ipairs(src.mobs) do
            if not isFriendly(m.friendly) and not m.notSeen then -- can't attack friendly ones; notSeen: your loot says no
                local e = byNpc[m.npcId] or { mob = m, items = {} }
                byNpc[m.npcId] = e
                e.items[#e.items + 1] = ns.Data.ItemName(id) or ("item " .. id)
                e.ids = e.ids or {}
                e.ids[#e.ids + 1] = id
            end
        end
    end

    -- Group spawns: one pin per grid cell per map, at the cell's average position.
    -- shortcut: a fixed grid (not zoom-aware); a zoom-aware grouping would need re-grouping on zoom.
    local cells, order = {}, {}
    for npcId, e in pairs(byNpc) do
        local sp = spawnCache[npcId]
        if not sp then
            sp = ns.Data.GetSpawns(npcId)
            spawnCache[npcId] = sp
        end
        for _, p in ipairs(sp) do
            local k = p.mapId .. ":" .. math.floor(p.x / GROUP_CELL) .. ":" .. math.floor(p.y / GROUP_CELL)
            local c = cells[k]
            if not c then
                c = { mapId = p.mapId, sx = 0, sy = 0, n = 0, kinds = {}, kindOrder = {}, items = {}, itemSeen = {},
                    ids = {}, idSeen = {} }
                cells[k] = c
                order[#order + 1] = k
            end
            c.sx, c.sy, c.n = c.sx + p.x, c.sy + p.y, c.n + 1
            local kind = c.kinds[npcId]
            if not kind then
                kind = { name = e.mob.name, minLevel = e.mob.minLevel, maxLevel = e.mob.maxLevel, count = 0 }
                c.kinds[npcId] = kind
                c.kindOrder[#c.kindOrder + 1] = kind
            end
            kind.count = kind.count + 1
            for _, it in ipairs(e.items) do
                if not c.itemSeen[it] then c.itemSeen[it] = true; c.items[#c.items + 1] = it end
            end
            for _, id in ipairs(e.ids) do
                if not c.idSeen[id] then c.idSeen[id] = true; c.ids[#c.ids + 1] = id end
            end
        end
    end

    farmPins = {}
    for _, k in ipairs(order) do
        local c = cells[k]
        table.sort(c.kindOrder, function(a, b) return a.count > b.count end)
        -- Several farm items here: the icon shows the one you still need most, a "+N" badge the rest.
        -- shortcut: the order is set when the pins are rebuilt (farm list changes), not on every bag change.
        table.sort(c.ids, function(a, b) return missing(a) > missing(b) end)
        local mobInfo
        if c.n == 1 then
            local only = c.kindOrder[1]
            mobInfo = { name = only.name, minLevel = only.minLevel, maxLevel = only.maxLevel, farmIds = c.ids }
        else
            mobInfo = { name = c.kindOrder[1].name, group = c.kindOrder, count = c.n, farmIds = c.ids }
        end
        farmPins[#farmPins + 1] = { mapId = c.mapId, x = c.sx / c.n, y = c.sy / c.n, small = true, count = c.n,
            itemId = c.ids[1], extra = #c.ids - 1, mob = mobInfo }
    end
    if setup() and WorldMapFrame:IsShown() then provider:RefreshAllData() end
end

-- Build the farm pins once the game (and QuestieDB) is ready.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    local tries = 0
    local function build()
        setup() -- the provider must exist so the pins show when the map opens
        -- RefreshFarmPins does nothing until QuestieDB is ready; a slow load left the pins empty until the farm list changed
        if not ns.Data.Available() and tries < 15 then tries = tries + 1; return C_Timer.After(2, build) end
        Map.RefreshFarmPins(true)
    end
    C_Timer.After(2, build)
end)

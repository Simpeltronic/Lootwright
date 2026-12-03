-- Lootwright MinimapPins.lua: the world map's spawns (Map.Lists) on the minimap, as small pins or, with the
-- option "Shaded areas instead of pins", as the merged shaded area (Map.AreaCells, flat squares). Drawn from your position in the same zone
-- map, so it only shows spawns in the zone you stand in. Round minimap assumed: spawns past its edge are skipped.
-- shortcut: the minimap's rectangle clips the area (it can poke out at a round minimap's corners).

local _, ns = ...
local DISC_TARGET = ns.Theme.MEDIA .. "disc_target"
local DISC_FARM = ns.Theme.MEDIA .. "disc_farm"
local FALLBACK_ICON = 134400
local OUTDOOR = { 300, 240, 180, 120, 80, 50 } -- minimap radius in yards per zoom level, used if the game has no GetViewRadius
local INDOOR = { 150, 120, 90, 60, 40, 25 }

local layer, items = nil, {}

local function item(i)
    local it = items[i]
    if not it then
        layer = layer or CreateFrame("Frame", nil, Minimap)
        layer:SetAllPoints(Minimap)
        layer:SetFrameLevel(Minimap:GetFrameLevel() + 3)
        layer:SetClipsChildren(true)
        it = {
            blob = layer:CreateTexture(nil, "ARTWORK", nil, 0),
            disc = layer:CreateTexture(nil, "ARTWORK", nil, 1),
            icon = layer:CreateTexture(nil, "ARTWORK", nil, 2),
        }
        it.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        for _, t in ipairs({ it.blob, it.icon }) do -- no seams between squares
            if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
        end
        items[i] = it
    end
    return it
end

local function hideFrom(n)
    for i = n, #items do
        local it = items[i]
        it.blob:Hide(); it.disc:Hide(); it.icon:Hide()
    end
end

local function viewYards()
    if C_Minimap and C_Minimap.GetViewRadius then
        local r = C_Minimap.GetViewRadius()
        if type(r) == "number" and r > 0 then return r end
    end
    local t = (IsIndoors and IsIndoors()) and INDOOR or OUTDOOR
    return t[(Minimap:GetZoom() or 0) + 1] or 150
end

local function draw()
    local db = LootwrightDB
    if not (db and db.mapPins ~= false and db.minimapSpawns ~= false and Minimap:IsVisible()) then return hideFrom(1) end
    local pins, farm, mobItem = ns.Map.Lists()
    if #pins + #farm == 0 then return hideFrom(1) end

    local pixels = Minimap:GetWidth() / 2
    local scale = pixels / viewYards()
    local facing = 0
    if GetCVar("rotateMinimap") == "1" then
        facing = GetPlayerFacing()
        if not facing then return hideFrom(1) end
    end
    local cs, sn = math.cos(facing), math.sin(facing)
    local area = ns.Map.AreaMode()
    local here, n = {}, 0 -- here[mapId] = your position and that map's size in yards, or false

    local function place(p, small, itemId)
        local me = here[p.mapId]
        if me == nil then
            local pos = C_Map.GetPlayerMapPosition(p.mapId, "player")
            local w, h = ns.Map.MapYards(p.mapId)
            if pos and w then
                local x, y = pos:GetXY()
                me = { x = x, y = y, w = w, h = h }
            end
            here[p.mapId] = me or false
        end
        if not me then return end
        local ox, oy = (p.x - me.x) * me.w * scale, -(p.y - me.y) * me.h * scale -- east, north on screen
        if facing ~= 0 then ox, oy = ox * cs + oy * sn, -ox * sn + oy * cs end -- a turning minimap puts your heading up
        if ox * ox + oy * oy > pixels * pixels then return end

        n = n + 1
        local it = item(n)
        if area then
            local d = p.w * scale * (facing ~= 0 and 1.15 or 1) -- a turning minimap needs a little extra so squares leave no gaps
            local a = p.edge and 0.5 or 1 -- the rim is half as strong, so the edge fades out
            it.disc:Hide()
            it.blob:SetSize(d, d)
            it.blob:SetRotation(facing)
            it.blob:ClearAllPoints()
            it.blob:SetPoint("CENTER", layer, "CENTER", ox, oy)
            if p.farm then it.blob:SetColorTexture(0.2, 0.21, 0.23, 0.55 * a) else it.blob:SetColorTexture(0.24, 0.21, 0.16, 0.55 * a) end
            it.blob:Show()
            if p.icon then -- this square's slice of the item picture
                it.icon:SetSize(d, d)
                it.icon:SetRotation(facing)
                it.icon:ClearAllPoints()
                it.icon:SetPoint("CENTER", layer, "CENTER", ox, oy)
                it.icon:SetTexture(C_Item.GetItemIconByID(p.icon) or FALLBACK_ICON)
                it.icon:SetTexCoord(p.tc[1], p.tc[2], p.tc[3], p.tc[4])
                it.icon:SetAlpha(0.7 * a)
                it.icon:Show()
            else
                it.icon:Hide()
            end
        else
            it.disc:SetTexture(small and DISC_FARM or DISC_TARGET)
            it.disc:SetSize(12, 12)
            it.disc:ClearAllPoints()
            it.disc:SetPoint("CENTER", layer, "CENTER", ox, oy)
            it.icon:SetTexture(itemId and C_Item.GetItemIconByID(itemId) or FALLBACK_ICON)
            it.icon:SetAlpha(1)
            it.icon:SetRotation(0)
            it.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            it.icon:SetSize(7, 7)
            it.icon:ClearAllPoints()
            it.icon:SetPoint("CENTER", it.disc, "CENTER")
            it.blob:Hide(); it.disc:Show(); it.icon:Show()
        end
    end

    if area then
        for _, c in ipairs(ns.Map.AreaCells()) do place(c) end
    else
        for _, p in ipairs(pins) do place(p, false, mobItem) end
        for _, p in ipairs(farm) do place(p, true, p.itemId) end
    end
    hideFrom(n + 1)
end

local clock = CreateFrame("Frame")
local since = 0
clock:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed
    if since < 0.1 then return end
    since = 0
    if not pcall(draw) then hideFrom(1) end -- positions can be unreadable (instances, combat limits): show nothing then
end)

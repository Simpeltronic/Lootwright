-- Lootwright Options.lua: the options window (/if options, the minimap button's right click, the Options button
-- in the main window): a section list on the left, rows with name, description and a control on the right, and a
-- search box over all of them. The game's Options > AddOns list has a Lootwright page that opens it.
-- Each feature toggle is LootwrightDB[key]; nil (default) means on, false means off.
-- Sub-addons are switched in the AddOns list; the "About" section only shows whether they're on.

local _, ns = ...
local Options = {}
ns.Options = Options

local T = ns.Theme

-- Grouped under headings ({ head = ... } entries); default-off toggles (defaultOff) are on only when true.
local TOGGLES = {
    { head = "Tooltips" },
    { key = "tooltip", label = "\"Drops from\" line on item tooltips",
      tip = "Item tooltips list the top 3 mobs that drop the item.",
      onChange = function() ns.UI.ClearTooltipCache() end },
    { key = "farmTooltip", label = "\"Farm:\" line on mob tooltips",
      tip = "Mobs that drop something on your farm list say so on their tooltip." },
    { head = "Maps" },
    { key = "mapPins", label = "Lootwright markers on the world map",
      tip = "Markers (pins or shaded areas, see Spawn markers) for the mob you clicked and for farm spawns. Also the \"Lootwright\" checkbox on the map itself.",
      onChange = function()
          if ns.Map.toggle then ns.Map.toggle:SetChecked(LootwrightDB.mapPins ~= false) end
          ns.Map.RefreshFarmPins(true)
      end },
    { key = "farmPins", label = "Mark mobs that drop your farm items",
      tip = "Marks every mob that drops a farm item or a material you still need, grouped where spawns are close together.",
      onChange = function() ns.Map.RefreshFarmPins(true) end },
    { key = "minimapSpawns", label = "Show spawns on the minimap",
      tip = "The same markers as on the world map, drawn on the minimap around you. Follows the world map markers option above." },
    { key = "mapArea", label = "Spawn markers",
      tip = "Pins, or shaded areas with the item's picture on the world map and the minimap (experimental). "
          .. "Spawns that are close together merge into one area. Hover a square for the mobs and items; click sets a waypoint.",
      pictures = { { "Pins", T.MEDIA .. "style_pins", false }, { "Shaded areas (experimental)", T.MEDIA .. "style_area", true } },
      onChange = function() ns.Map.Refresh() end },
    { key = "mapToggle", label = "\"Lootwright\" checkbox on the map",
      tip = "The small checkbox in the map's bottom-right corner that shows or hides Lootwright's markers. "
          .. "Hide it if it covers something; the markers option above still works.",
      onChange = function()
          if ns.Map.toggle then ns.Map.toggle:SetShown(LootwrightDB.mapToggle ~= false) end
      end },
    { key = "arrow", label = "Waypoint arrow when you click a marker",
      tip = "Shows an arrow and distance to the spawn. The map marker is set either way." },
    { head = "Farming" },
    { key = "tracker", label = "Farm tracker on screen", defaultOff = true,
      tip = "A small panel that shows your farm list all the time. Drag an item from your bags onto it to farm it. "
          .. "Also /if mini.",
      onChange = function() ns.Tracker.Refresh() end },
    { key = "goalSound", label = "Play \"Job's done!\" when a goal is reached", defaultOff = true,
      tip = "A short sound when a farm item or recipe reaches its goal. /if sound plays it so you can check the volume." },
    { key = "farmAlerts", label = "Farm updates on screen (chat always)",
      tip = "Goal reached, material ready and \"craft it\" messages. They always go to chat." },
    { head = "General" },
    { key = "minimapButton", label = "Minimap button",
      tip = "The Lootwright emblem on the minimap. Left-click opens the window, right-click opens these options.",
      onChange = function() ns.MinimapButton.Refresh() end },
    { key = "recordLoot", label = "Help improve drop rates: record my loot", defaultOff = true,
      tip = "Counts the corpses you loot and what was on them, on this PC only, so mob tooltips show your own drop rate. "
          .. "Share it with /if share; Lootwright reminds you now and then. No names or positions. "
          .. "Paused while you're in a group, because shared loot would make rates too high." },
    { key = "reminderBox", label = "Share reminder as a pop-up window", defaultOff = true,
      tip = "When you have 100 or more new counted corpses, Lootwright reminds you once per session. By default that is "
          .. "a line in chat with a click link. Tick this to get a small window in the middle of the screen instead." },
}


-- Default-on toggles are on unless set to false; default-off toggles only when set to true.
-- (Features read LootwrightDB[key] directly with the same rule.)
local function isChecked(t)
    if t.defaultOff then return LootwrightDB[t.key] == true end
    return LootwrightDB[t.key] ~= false
end

local SUBADDONS = {
    { name = "Lootwright_Data", label = "Lootwright - Data", what = "recipes, boss loot (ForeverDB.net), mob drop rates (CMaNGOS, players' shared loot)" },
    { name = "Lootwright_Professions", label = "Lootwright - Professions", what = "the Professions tab" },
}

local function subAddonState(name)
    if C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) then return "on" end
    local ok, state = pcall(C_AddOns.GetAddOnEnableState, name, UnitName("player"))
    if ok and type(state) == "number" and state > 0 then return "on (loads when needed)" end
    local ok2, exists = pcall(C_AddOns.DoesAddOnExist, name)
    if ok2 and exists == false then return "not installed" end
    return "off"
end


local WIN_W, WIN_H, NAV_W = 740, 520, 168
local TEXT_W, ROW_MIN = 330, 46

-- The sections: the headings of TOGGLES, then About (parts and thanks).
local SECTIONS = {}
for _, t in ipairs(TOGGLES) do
    if t.head then SECTIONS[#SECTIONS + 1] = { name = t.head, rows = {} }
    else
        t.section = SECTIONS[#SECTIONS].name
        local rows = SECTIONS[#SECTIONS].rows
        rows[#rows + 1] = t
    end
end
SECTIONS[#SECTIONS + 1] = { name = "About", about = true }

local win, nav, box, searchBox, scratch
local current = SECTIONS[1].name

-- How tall some wrapped text comes out, measured with a hidden font string.
local function textHeight(template, text, width)
    if not scratch then scratch = UIParent:CreateFontString(nil, "OVERLAY", template); scratch:Hide() end
    scratch:SetFontObject(template)
    scratch:SetWidth(width)
    scratch:SetText(text)
    return scratch:GetStringHeight()
end

-- The rows for the scroll list: { kind = "head"|"toggle"|"info", ... , h = height }.
local function aboutRows()
    local out = { { kind = "head", text = "Parts", h = 30 },
        { kind = "info", text = "|cff999999Turn these on or off in the AddOns list on the character screen, then /reload.|r", h = 24 } }
    for _, sub in ipairs(SUBADDONS) do
        out[#out + 1] = { kind = "info", text = sub.label .. ": |cffffffff" .. subAddonState(sub.name) .. "|r  |cff999999(" .. sub.what .. ")|r",
            h = 8 + textHeight("GameFontNormalSmall", sub.label .. ": " .. subAddonState(sub.name) .. " (" .. sub.what .. ")", 470) }
    end
    local lib = ns.Lib()
    local names = lib and lib.Contributors and lib.Contributors() or {}
    local thanks = #names > 0 and table.concat(names, ", ")
        or "Players who share their loot (/if share) and give a nickname are thanked here."
    out[#out + 1] = { kind = "head", text = "Thank you", h = 34 }
    out[#out + 1] = { kind = "info", text = thanks, template = "GameFontHighlightSmall", h = 8 + textHeight("GameFontHighlightSmall", thanks, 470) }
    return out
end

local function rowFor(t)
    if t.pictures then -- a picture row: the description spans the row, the two screenshots sit under it
        return { kind = "toggle", t = t, h = 22 + textHeight("GameFontDisableSmall", t.tip, 500) + 14 + 126 + 16 }
    end
    return { kind = "toggle", t = t, h = math.max(ROW_MIN, 22 + textHeight("GameFontDisableSmall", t.tip, TEXT_W) + 12) }
end

local function listFor(query)
    local out = {}
    if query ~= "" then
        local q = query:lower()
        for _, sec in ipairs(SECTIONS) do
            local first = true
            for _, t in ipairs(sec.rows or {}) do
                if t.label:lower():find(q, 1, true) or t.tip:lower():find(q, 1, true) then
                    if first then out[#out + 1] = { kind = "head", text = sec.name, h = 30 }; first = false end
                    out[#out + 1] = rowFor(t)
                end
            end
        end
        if #out == 0 then out[1] = { kind = "info", text = "|cff999999Nothing matches \"" .. query .. "\".|r", h = 30 } end
        return out
    end
    for _, sec in ipairs(SECTIONS) do
        if sec.name == current then
            if sec.about then return aboutRows() end
            out[1] = { kind = "head", text = sec.name, h = 30 }
            for _, t in ipairs(sec.rows) do out[#out + 1] = rowFor(t) end
        end
    end
    return out
end

local function show()
    if not box then return end -- the search box can call this while the window is still being built
    local query = searchBox and searchBox:GetText() or ""
    for _, b in ipairs(nav) do b:SetOn(query == "" and b.section == current) end
    box:SetDataProvider(CreateDataProvider(listFor(query)))
end

local function setToggle(t, on)
    LootwrightDB[t.key] = on
    if t.onChange then t.onChange() end
end

-- One row button (built once, then reused by the scroll list for any row).
local function initRow(b, d)
    if not b.built then
        b.built = true
        b.head = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        b.head:SetPoint("BOTTOMLEFT", 4, 6)
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.label:SetPoint("TOPLEFT", 4, -8)
        b.label:SetWidth(TEXT_W); b.label:SetJustifyH("LEFT")
        b.desc = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.desc:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -3)
        b.desc:SetWidth(TEXT_W); b.desc:SetJustifyH("LEFT"); b.desc:SetWordWrap(true)
        b.info = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.info:SetPoint("TOPLEFT", 4, -4)
        b.info:SetWidth(470); b.info:SetJustifyH("LEFT"); b.info:SetWordWrap(true)
        b.line = T.Line(b, T.C.line)
        b.line:SetPoint("BOTTOMLEFT", 0, 0); b.line:SetPoint("BOTTOMRIGHT", 0, 0); b.line:SetHeight(1)
        b.switch = T.Pill(b, "Off", "filter")
        b.switch:SetSize(58, 22)
        b.switch:SetPoint("RIGHT", -6, 0)
        b.switch:SetScript("OnClick", function(self)
            local t = self:GetParent().t
            setToggle(t, not isChecked(t))
            self:GetParent():Refresh()
        end)
        b.tiles = {}
        for i = 1, 2 do
            local tile = CreateFrame("Button", nil, b, "BackdropTemplate")
            tile:SetSize(208, 126)
            T.Backdrop(tile, nil, T.C.line)
            tile.pic = tile:CreateTexture(nil, "ARTWORK")
            tile.pic:SetSize(204, 102)
            tile.pic:SetPoint("TOP", 0, -2)
            tile.cap = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            tile.cap:SetPoint("BOTTOM", 0, 5)
            tile:SetScript("OnClick", function(self)
                local par = self:GetParent()
                setToggle(par.t, self.value and true or nil)
                par:Refresh()
            end)
            tile:SetScript("OnEnter", function(self) if not self.on then self:SetBackdropBorderColor(T.RGB(T.C.muted)) end end)
            tile:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(T.RGB(self.on and T.C.brass or T.C.line)) end)
            b.tiles[i] = tile
        end
        function b:Refresh()
            local t = self.t
            if not t then return end
            if t.pictures then
                for _, tile in ipairs(self.tiles) do
                    tile.on = (LootwrightDB[t.key] == true) == tile.value
                    tile:SetBackdropBorderColor(T.RGB(tile.on and T.C.brass or T.C.line))
                    tile.cap:SetTextColor(T.RGB(tile.on and T.C.white or T.C.muted))
                end
            else
                local on = isChecked(t)
                self.switch:SetText(on and "On" or "Off")
                self.switch:SetOn(on)
            end
        end
    end
    b.t = d.t
    b.head:SetShown(d.kind == "head"); b.label:SetShown(d.kind == "toggle"); b.desc:SetShown(d.kind == "toggle")
    b.info:SetShown(d.kind == "info"); b.line:SetShown(d.kind == "toggle"); b.switch:SetShown(false)
    for _, tile in ipairs(b.tiles) do tile:Hide() end
    if d.kind == "head" then
        b.head:SetText(d.text)
    elseif d.kind == "info" then
        b.info:SetFontObject(d.template or "GameFontNormalSmall")
        b.info:SetText(d.text)
    else
        b.label:SetText(d.t.label)
        b.desc:SetText(d.t.tip)
        b.desc:SetWidth(d.t.pictures and 500 or TEXT_W)
        if d.t.pictures then
            for i, spec in ipairs(d.t.pictures) do
                local tile = b.tiles[i]
                tile.cap:SetText(spec[1]); tile.pic:SetTexture(spec[2]); tile.value = spec[3]
                tile:ClearAllPoints()
                tile:SetPoint("TOPLEFT", b.desc, "BOTTOMLEFT", (i - 1) * 220, -12)
                tile:Show()
            end
        else
            b.switch:Show()
        end
        b:Refresh()
    end
end

local function build()
    win = CreateFrame("Frame", "LootwrightOptions", UIParent, "BackdropTemplate")
    win:Hide()
    win:SetSize(WIN_W, WIN_H)
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    T.Backdrop(win, T.C.bg, T.C.muted, 0.98)
    tinsert(UISpecialFrames, "LootwrightOptions") -- Escape closes it

    local emblem = win:CreateTexture(nil, "ARTWORK")
    emblem:SetTexture(T.MEDIA .. "emblem_32")
    emblem:SetSize(24, 24)
    emblem:SetPoint("TOPLEFT", 12, -8)
    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", emblem, "RIGHT", 8, 0)
    title:SetText("Lootwright options")
    local close = CreateFrame("Button", nil, win)
    close:SetSize(22, 22) -- the same close button as the main window
    close:SetPoint("TOPRIGHT", -8, -10)
    close:SetFrameLevel(win:GetFrameLevel() + 10)
    local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    x:SetPoint("CENTER"); x:SetText("×"); x:SetTextColor(T.RGB(T.C.muted))
    close:SetScript("OnEnter", function() x:SetTextColor(T.RGB(T.C.white)) end)
    close:SetScript("OnLeave", function() x:SetTextColor(T.RGB(T.C.muted)) end)
    close:SetScript("OnClick", function() win:Hide() end)
    local headLine = T.Line(win, T.C.line)
    headLine:SetPoint("TOPLEFT", 1, -40); headLine:SetPoint("TOPRIGHT", -1, -40); headLine:SetHeight(1)

    searchBox = CreateFrame("EditBox", nil, win, "SearchBoxTemplate")
    searchBox:SetSize(190, 20)
    searchBox:SetPoint("TOPRIGHT", -46, -10)
    searchBox:SetFrameLevel(win:GetFrameLevel() + 10)
    searchBox:SetAutoFocus(false)
    if searchBox.Instructions then searchBox.Instructions:SetText("Search options") end
    searchBox:HookScript("OnTextChanged", function() show() end)
    searchBox:HookScript("OnEnterPressed", searchBox.ClearFocus)
    T.StyleEditBox(searchBox)

    -- Dragging works along the top, left of the search box (a drag bar over the box would take its clicks).
    local drag = CreateFrame("Frame", nil, win)
    drag:SetPoint("TOPLEFT"); drag:SetPoint("BOTTOMRIGHT", win, "TOPRIGHT", -250, -40)
    drag:EnableMouse(true)
    drag:SetScript("OnMouseDown", function() win:StartMoving() end)
    drag:SetScript("OnMouseUp", function() win:StopMovingOrSizing() end)

    local navLine = T.Line(win, T.C.line)
    navLine:SetPoint("TOPLEFT", NAV_W, -41); navLine:SetPoint("BOTTOMLEFT", NAV_W, 1); navLine:SetWidth(1)
    nav = {}
    for i, sec in ipairs(SECTIONS) do
        local b = CreateFrame("Button", nil, win)
        b:SetSize(NAV_W - 1, 30)
        b:SetPoint("TOPLEFT", 1, -52 - (i - 1) * 32)
        b.section = sec.name
        b.sel = b:CreateTexture(nil, "BACKGROUND")
        b.sel:SetAllPoints(); b.sel:SetTexture("Interface\\Buttons\\WHITE8x8"); b.sel:SetVertexColor(T.RGB(T.C.sel))
        b.bar = b:CreateTexture(nil, "OVERLAY")
        b.bar:SetTexture("Interface\\Buttons\\WHITE8x8"); b.bar:SetVertexColor(T.RGB(T.C.brass))
        b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT"); b.bar:SetWidth(3)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetPoint("LEFT", 16, 0)
        b.text:SetText(sec.name)
        b:SetHighlightTexture("Interface\\Buttons\\WHITE8x8", "ADD")
        b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.05)
        function b:SetOn(on)
            self.sel:SetShown(on); self.bar:SetShown(on)
            self.text:SetTextColor(T.RGB(on and T.C.white or T.C.muted))
        end
        b:SetScript("OnClick", function(self)
            current = self.section
            if searchBox:GetText() ~= "" then searchBox:SetText("") else show() end
        end)
        nav[#nav + 1] = b
    end

    box = CreateFrame("Frame", nil, win, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", NAV_W + 16, -50)
    box:SetPoint("BOTTOMRIGHT", -34, 12)
    local bar = CreateFrame("EventFrame", nil, win, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtentCalculator(function(_, d) return d.h end)
    view:SetElementInitializer("Button", initRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)

    win:SetScript("OnShow", show)
end

-- The game's Options > AddOns page: a button that opens the window.
local panel, category
local function buildPanel()
    panel = CreateFrame("Frame")
    panel.name = "Lootwright"
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Lootwright")
    local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("The options have their own window (also /if options).")
    local open = T.Button(panel, "Open Lootwright options", 180, 24)
    open:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -14)
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        Options.Open()
    end)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "Lootwright")
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

function Options.Open()
    if not win then build() end
    win:SetShown(not win:IsShown())
end

-- Register the game's Options page once saved variables are loaded.
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function() if not panel then buildPanel() end end)

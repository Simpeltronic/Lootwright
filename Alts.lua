-- Lootwright Alts.lua: what your other characters carry, so the Farm tab can say where your stock is.
-- LootwrightDB.alts = { [character] = { name, t = when bags were saved, bags = { [itemId] = count },
--                                       bank = { [itemId] = count }, bankT = when the bank was last open } }
-- Bags are saved after bag changes. The bank can only be read while it is open (checked on Forever: every
-- bank tab reads 0 slots when closed), so it is saved while you stand at the banker and shows "as of your
-- last visit". Only the character bank is read: the account/warband bank tabs have no slots on this client.
-- /if bank prints which bag slots the game lets us read (the probe this was built from), /if alts lists them.

local _, ns = ...
local Alts = {}
ns.Alts = Alts

-- Every bag index the client knows, lowest first: { { name = "Backpack", index = 0 }, ... }
local function bagIndexes()
    local out = {}
    for name, index in pairs(Enum.BagIndex or {}) do
        if type(index) == "number" then out[#out + 1] = { name = name, index = index } end
    end
    table.sort(out, function(a, b) return a.index < b.index end)
    return out
end

-- The indexes whose names match a pattern, e.g. "^Bag" for the backpack and bags.
local function indexesLike(...)
    local out = {}
    for _, b in ipairs(bagIndexes()) do
        for _, pattern in ipairs({ ... }) do
            if b.name:find(pattern) then out[#out + 1] = b.index break end
        end
    end
    return out
end

-- { [itemId] = count } over some bag indexes, and how many slots they have in all.
local function countBags(indexes)
    local out, slotsTotal = {}, 0
    for _, bag in ipairs(indexes) do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
        slots = ok and tonumber(slots) or 0
        slotsTotal = slotsTotal + slots
        for slot = 1, slots do
            local ok2, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok2 and type(info) == "table" and info.itemID then
                out[info.itemID] = (out[info.itemID] or 0) + (info.stackCount or 1)
            end
        end
    end
    return out, slotsTotal
end

local function charKey()
    local name = UnitName("player") or "?"
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or ""
    return realm ~= "" and (name .. "-" .. realm) or name
end

local function bankOpen() return BankFrame ~= nil and BankFrame:IsShown() end

-- Saves this character's bags, and the bank too while it is open and readable.
local pending
local function snapshot()
    pending = nil
    if type(LootwrightDB) ~= "table" then return end
    LootwrightDB.alts = LootwrightDB.alts or {}
    local me = LootwrightDB.alts[charKey()] or {}
    LootwrightDB.alts[charKey()] = me
    me.name, me.t = UnitName("player"), time()
    local bags, slots = countBags(indexesLike("^Backpack$", "^Bag_", "^ReagentBag$"))
    if slots > 0 then me.bags = bags end -- a logout reads 0 slots; never save that as "empty bags"
    if bankOpen() then
        local bank, slots = countBags(indexesLike("^CharacterBankTab_"))
        if slots > 0 then me.bank, me.bankT = bank, time() end
    end
end

-- One snapshot a moment after a burst of events (looting fires many bag updates).
local function later(seconds)
    if pending then return end
    pending = true
    C_Timer.After(seconds, snapshot)
end

local f = CreateFrame("Frame")
for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED" }) do
    pcall(f.RegisterEvent, f, ev) -- an event this client doesn't have is skipped
end
f:SetScript("OnEvent", function(_, event)
    later(event == "BANKFRAME_OPENED" and 1.5 or 3)
end)

-- The other characters that have this item: { { name, bags, bank, t, bankT }, ... }, by name.
function Alts.Others(itemId)
    local out = {}
    local me = charKey()
    for key, a in pairs(type(LootwrightDB) == "table" and LootwrightDB.alts or {}) do
        if key ~= me then
            local bags, bank = a.bags and a.bags[itemId] or 0, a.bank and a.bank[itemId] or 0
            if bags + bank > 0 then
                out[#out + 1] = { name = a.name or key, bags = bags, bank = bank, t = a.t, bankT = a.bankT }
            end
        end
    end
    table.sort(out, function(x, y) return x.name < y.name end)
    return out
end

local function ago(t)
    if not t then return "never" end
    local days = math.floor((time() - t) / 86400)
    return days <= 0 and "today" or (days .. (days == 1 and " day" or " days") .. " ago")
end

-- Adds "Alts: ..." lines to a tooltip, nothing when no other character has the item.
function Alts.AddTooltipLines(tooltip, itemId)
    for _, other in ipairs({ "Syndicator", "Bagnon", "BagBrother", "Baganator", "Altoholic" }) do
        if C_AddOns and C_AddOns.IsAddOnLoaded(other) then return end -- these already list every character's stock on item tooltips
    end
    local others = Alts.Others(itemId)
    if #others == 0 then return end
    tooltip:AddLine("Your other characters:", 0.7, 0.7, 0.7)
    for _, o in ipairs(others) do
        local parts = {}
        if o.bags > 0 then parts[#parts + 1] = o.bags .. " in bags" end
        if o.bank > 0 then parts[#parts + 1] = o.bank .. " in bank (as of " .. ago(o.bankT) .. ")" end
        tooltip:AddDoubleLine("  " .. o.name, table.concat(parts, ", "), 1, 1, 1, 0.8, 0.8, 0.8)
    end
end

-- /if alts: the saved characters.
function Alts.List()
    local rows = {}
    for key, a in pairs(type(LootwrightDB) == "table" and LootwrightDB.alts or {}) do
        local nb, nk = 0, 0
        for _ in pairs(a.bags or {}) do nb = nb + 1 end
        for _ in pairs(a.bank or {}) do nk = nk + 1 end
        rows[#rows + 1] = string.format("%s: %d kinds in bags (%s), %d in bank (%s)", a.name or key, nb, ago(a.t), nk, ago(a.bankT))
    end
    table.sort(rows)
    ns.say(#rows == 0 and "No characters saved yet: bags are saved after the next bag change." or ("Saved characters:\n" .. table.concat(rows, "\n")))
end

-- /if bank: one line per bag index with its slot and item counts (the probe used to build this).
function Alts.Probe()
    ns.say("Bag probe (" .. (bankOpen() and "at the bank" or "bank frame not shown") .. "):")
    for _, b in ipairs(bagIndexes()) do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, b.index)
        slots = ok and tonumber(slots) or 0
        local items = 0
        for slot = 1, slots do
            local ok2, info = pcall(C_Container.GetContainerItemInfo, b.index, slot)
            if ok2 and info then items = items + 1 end
        end
        ns.say(string.format("  %s (%d): %d slots, %d items", b.name, b.index, slots, items))
    end
end

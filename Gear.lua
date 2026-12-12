-- Gear: which items have a bonus that depends on where you stand, and whether it counts right here.
--
-- Three sources, in this order:
--   1. Data.items  - gear the game's tables tie to a biome or to a list of named zones;
--   2. Data.sets   - set bonuses of that kind (they count once enough pieces are worn);
--   3. the item's own tooltip, for gear the tables do not know (an item added after the data was read):
--      a sentence that says "... in Snowy areas" / "... in Strongholds and Cities" names its biomes.
--      English wording only; read once per item and remembered for the session.
local _, ns = ...

local Gear = {}
ns.Gear = Gear

local Data = ns.Data

Gear.scanned = {} -- [item] = { biome key, ... } or false: what its tooltip said
Gear.stats = { scans = 0, found = 0, notGear = 0, notLoaded = 0, volatile = 0 }

local setsOf = {} -- [item] = { set, ... }
for _, set in ipairs(Data.sets) do
    for _, item in ipairs(set.items) do
        setsOf[item] = setsOf[item] or {}
        table.insert(setsOf[item], set)
    end
end

local WORDS = {} -- a word of a tooltip -> the biome it names
for _, biome in ipairs(Data.biomes) do
    for _, word in ipairs(biome.words) do
        WORDS[word] = biome.key
    end
end

------------------------------------------------------------------------
-- Reading a tooltip's lines
------------------------------------------------------------------------
-- a set bonus the game shows in grey is one you do not have
local function isGrey(color)
    if ns.IsSecret(color) or type(color) ~= "table" then
        return false
    end
    local r, g, b = color.r, color.g, color.b
    if ns.AnySecret(r, g, b) or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
        return false
    end
    return math.abs(r - 0.5) < 0.06 and math.abs(g - 0.5) < 0.06 and math.abs(b - 0.5) < 0.06
end

-- The biome keys a tooltip's lines name, in the order biomes are shown (nil when none), and whether the
-- answer can change with what is worn (a set bonus line).
function Gear.Scan(lines)
    if ns.IsSecret(lines) or type(lines) ~= "table" then
        return nil, false
    end
    local found, volatile = {}, false
    for _, line in ipairs(lines) do
        local text = not ns.IsSecret(line) and type(line) == "table" and ns.ReadableString(line.leftText) or nil
        if text then
            local lower = string.lower(text)
            local setLine = string.find(lower, "^%(%d+%) set:") or string.find(lower, "^set:")
            local counts = true
            if setLine then
                counts = not isGrey(line.leftColor)
            end
            for sentence in string.gmatch(lower, "[^%.]+") do
                if string.find(sentence, " area", 1, true) or string.find(sentence, "stronghold", 1, true) then
                    for word, key in pairs(WORDS) do
                        if string.find(sentence, word, 1, true) then
                            if setLine then
                                volatile = true
                            end
                            if counts then
                                found[key] = true
                            end
                        end
                    end
                end
            end
        end
    end
    local keys = {}
    for _, biome in ipairs(Data.biomes) do
        if found[biome.key] then
            keys[#keys + 1] = biome.key
        end
    end
    return (#keys > 0) and keys or nil, volatile
end

-- is this item something that is worn? nil when the client does not say
local function isGear(item)
    local api = type(C_Item) == "table" and C_Item or nil
    local answer = api and ns.Readable(api.GetItemInfoInstant, item)
    if not answer or type(answer[4]) ~= "string" then
        return nil
    end
    local slot = answer[4]
    return slot ~= "" and slot ~= "INVTYPE_NON_EQUIP_IGNORE" and slot ~= "INVTYPE_BAG"
end

-- what the tooltip of an item the tables do not know says: a list of biome keys, false (nothing), or nil
-- (not known yet: the item is still loading)
local function scanned(item, lines)
    local cached = Gear.scanned[item]
    if cached ~= nil then
        return cached
    end
    if isGear(item) == false then
        Gear.stats.notGear = Gear.stats.notGear + 1
        Gear.scanned[item] = false
        return false
    end
    if lines == nil then
        local info = type(C_TooltipInfo) == "table" and ns.First(C_TooltipInfo.GetItemByID, item)
        lines = type(info) == "table" and info.lines or nil
    end
    if ns.IsSecret(lines) or type(lines) ~= "table" or #lines < 2 then
        Gear.stats.notLoaded = Gear.stats.notLoaded + 1
        return nil
    end
    Gear.stats.scans = Gear.stats.scans + 1
    local keys, volatile = Gear.Scan(lines)
    if volatile then
        Gear.stats.volatile = Gear.stats.volatile + 1
        return keys or false -- a set bonus: asked again next time, it changes with what is worn
    end
    if keys then
        Gear.stats.found = Gear.stats.found + 1
    end
    Gear.scanned[item] = keys or false
    return keys or false
end

------------------------------------------------------------------------
-- What is worn
------------------------------------------------------------------------
local FIRST_SLOT, LAST_SLOT = 1, 19
local worn -- [item] = how many of it are worn

function Gear:Worn()
    if not worn then
        worn = {}
        for slot = FIRST_SLOT, LAST_SLOT do
            local item = ns.ReadableNumber(ns.First(GetInventoryItemID, "player", slot))
            if item then
                worn[item] = (worn[item] or 0) + 1
            end
        end
    end
    return worn
end

local function piecesWorn(set)
    local have, count = Gear:Worn(), 0
    for _, item in ipairs(set.items) do
        if have[item] then
            count = count + 1
        end
    end
    return count
end

------------------------------------------------------------------------
-- An item's state
------------------------------------------------------------------------
local function countsHere(where, here)
    for _, entry in ipairs(where) do
        if type(entry) == "string" then
            if here.biomes[entry] then
                return true
            end
        elseif here.zones[entry] then
            return true
        end
    end
    return false
end

-- nil for an item whose bonus does not depend on the place; else
-- { active = bool, parts = { { where, here, set, worn, need, active, source }, ... } }
function Gear:State(item, lines)
    if type(item) ~= "number" then
        return nil
    end
    local own, sets = Data.items[item], setsOf[item]
    local source = "data"
    if not own and not sets then
        own = scanned(item, lines) or nil
        source = "tooltip"
        if not own then
            return nil
        end
    end
    local here = ns.Where.here
    local state = { active = false, parts = {} }
    if own then
        local on = countsHere(own, here)
        state.parts[#state.parts + 1] = { where = own, here = on, active = on, source = source }
        state.active = state.active or on
    end
    for _, set in ipairs(sets or {}) do
        local on = countsHere(set.where, here)
        local have = piecesWorn(set)
        local active = on and have >= set.need
        state.parts[#state.parts + 1] = {
            where = set.where, here = on, set = set, worn = have, need = set.need, active = active, source = "data",
        }
        state.active = state.active or active
    end
    return state
end

function Gear:IsActive(item)
    local state = self:State(item)
    return state ~= nil and state.active
end

-- the biomes of a "where" list as a set, and whether it names zones too
local function split(where)
    local biomes, anyBiome, anyZone = {}, false, false
    for _, entry in ipairs(where) do
        if type(entry) == "string" then
            biomes[entry], anyBiome = true, true
        else
            anyZone = true
        end
    end
    return biomes, anyBiome, anyZone
end

-- a part that names biomes none of which has a place in the game (Volcanic): it can count nowhere
function Gear.Nowhere(part)
    local biomes, anyBiome = split(part.where)
    if not anyBiome then
        return false
    end
    for key in pairs(biomes) do
        if #ns.Where.byKey[key].areas > 0 then
            return false
        end
    end
    return true
end

-- one line of words for one part of an item's state, and whether it is the good news
function Gear.Describe(part)
    local biomes, anyBiome = split(part.where)
    local label = part.set and ("Set bonus (" .. part.need .. " pieces)") or (anyBiome and "Biome bonus" or "Zone bonus")
    local names = anyBiome and ns.Where.Text(biomes, false, true) or nil
    if part.active then
        local which = {}
        for key in pairs(biomes) do
            if ns.Where.here.biomes[key] then
                which[key] = true
            end
        end
        local now = next(which) and ns.Where.Text(which, false, true) or nil
        return label .. " active here" .. (now and (" (" .. now .. ")") or ""), true
    end
    if part.here and part.set then
        return label .. ": this place counts - " .. part.worn .. " of " .. part.need .. " worn", false
    end
    if anyBiome then
        if Gear.Nowhere(part) then
            return label .. ": " .. names .. " - the game has no such place yet", false
        end
        return label .. ": not here (" .. names .. ")", false
    end
    return label .. ": not here", false
end

function Gear.Name(item)
    local api = type(C_Item) == "table" and C_Item or nil
    return ns.ReadableString(api and ns.First(api.GetItemNameByID, item))
        or ns.ReadableString(api and ns.First(api.GetItemInfo, item))
        or ("item " .. tostring(item))
end

------------------------------------------------------------------------
-- What you carry
------------------------------------------------------------------------
local BAGS = { 0, 1, 2, 3, 4 }
Gear.BAGS = BAGS

-- the bag slots holding gear whose bonus counts here: { ["bag:slot"] = item }, how many
function Gear:ActiveInBags()
    local api = type(C_Container) == "table" and C_Container or nil
    local found, count = {}, 0
    if not api then
        return found, 0
    end
    for _, bag in ipairs(BAGS) do
        local slots = ns.ReadableNumber(ns.First(api.GetContainerNumSlots, bag)) or 0
        for slot = 1, slots do
            local item = ns.ReadableNumber(ns.First(api.GetContainerItemID, bag, slot))
            if item and self:IsActive(item) then
                found[bag .. ":" .. slot] = item
                count = count + 1
            end
        end
    end
    return found, count
end

-- everything place-dependent you wear or carry: { worn = { { item, active } ... }, bags = { ... } }
function Gear:Carried()
    local out = { worn = {}, bags = {} }
    local seen = {}
    for slot = FIRST_SLOT, LAST_SLOT do
        local item = ns.ReadableNumber(ns.First(GetInventoryItemID, "player", slot))
        local state = item and self:State(item)
        if state then
            out.worn[#out.worn + 1] = { item = item, active = state.active, state = state }
            seen[item] = true
        end
    end
    local api = type(C_Container) == "table" and C_Container or nil
    for _, bag in ipairs(api and BAGS or {}) do
        local slots = ns.ReadableNumber(ns.First(api.GetContainerNumSlots, bag)) or 0
        for slot = 1, slots do
            local item = ns.ReadableNumber(ns.First(api.GetContainerItemID, bag, slot))
            if item and not seen[item] then
                local state = self:State(item)
                if state then
                    out.bags[#out.bags + 1] = { item = item, active = state.active, state = state }
                    seen[item] = true
                end
            end
        end
    end
    return out
end

------------------------------------------------------------------------
-- '/biome': where you stand, in words
------------------------------------------------------------------------
function ns.Status()
    local here = ns.Where.here
    local place = here.sub and here.zone and (here.sub .. ", " .. here.zone) or here.zone or here.sub or "this place"
    if next(here.biomes) then
        ns:Print(place .. ": " .. ns.Where.Text(here.biomes) .. ".")
    else
        ns:Print(place .. ": no biome.")
    end
    -- only the gear whose bonus counts here is named: what does not count is not news
    local carried = Gear:Carried()
    local function boosted(entries)
        local names = {}
        for _, entry in ipairs(entries) do
            if entry.active then
                names[#names + 1] = Gear.Name(entry.item)
            end
        end
        return names
    end
    local worn, bags = boosted(carried.worn), boosted(carried.bags)
    if #worn > 0 then
        print("   |cff40ff80boosted here, worn:|r " .. table.concat(worn, ", "))
    end
    if #bags > 0 then
        print("   |cff40ff80boosted here, in your bags:|r " .. table.concat(bags, ", "))
    end
    if #worn + #bags == 0 then
        if #carried.worn + #carried.bags > 0 then
            print("   none of your gear is boosted here.")
        else
            print("   you carry no gear whose bonus depends on the place.")
        end
    end
    print("   |cffffd100/biome help|r lists the commands.")
end

------------------------------------------------------------------------
-- Wiring
------------------------------------------------------------------------
ns:On("PLAYER_EQUIPMENT_CHANGED", function()
    worn = nil
    ns:Fire("GEAR_CHANGED")
end)
ns:Listen("LOGIN", function()
    worn = nil
end)

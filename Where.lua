-- Where: which biomes the ground under your feet belongs to, and which a map shows.
--
-- The game has no call that names a biome. What it has is the list of areas each biome covers (Data.lua,
-- read from the game's own tables) and the name of the place you are in. An area counts when
--   * the zone you are in is that area (its name is the zone's name), or
--   * the sub-zone you are in is that area (Everlook, Booty Bay ... - and its zone is the right one), or
--   * the dungeon, raid or battleground you are in has that area's map, or
--   * the spot you stand on lies in that area (the map's own answer for your position).
-- The same rule the server uses: a bonus "in Snowy areas" counts anywhere in a Snowy zone.
--
-- Names are the client's own (C_Map.GetAreaInfo), so they match in every language; Data's English names
-- are only the fallback.
local _, ns = ...

local Where = {}
ns.Where = Where

local Data = ns.Data

-- the colour each biome is written in
Where.COLORS = {
    forest = { 0.47, 0.86, 0.38 },
    swamp = { 0.45, 0.72, 0.58 },
    wasteland = { 0.82, 0.62, 0.42 },
    desert = { 0.96, 0.86, 0.52 },
    snowy = { 0.70, 0.90, 1.00 },
    mountain = { 0.78, 0.78, 0.84 },
    haunted = { 0.76, 0.58, 0.96 },
    cave = { 0.70, 0.62, 0.54 },
    city = { 1.00, 0.82, 0.00 },
    volcanic = { 1.00, 0.47, 0.22 },
}

Where.byKey = {}        -- [biome key] = the biome
Where.areaBiomes = {}   -- [area] = { biome key, ... }
Where.areaZones = {}    -- [area] = { zone-list id, ... }
Where.stats = { reads = 0, changes = 0, named = 0, unnamed = 0 }
Where.here = { biomes = {}, zones = {}, areas = {}, signature = "" }

for _, biome in ipairs(Data.biomes) do
    Where.byKey[biome.key] = biome
    for _, area in ipairs(biome.areas) do
        Where.areaBiomes[area] = Where.areaBiomes[area] or {}
        table.insert(Where.areaBiomes[area], biome.key)
    end
end
for group, areas in pairs(Data.zones) do
    for _, area in ipairs(areas) do
        Where.areaZones[area] = Where.areaZones[area] or {}
        table.insert(Where.areaZones[area], group)
    end
end

local function known(area)
    return Where.areaBiomes[area] ~= nil or Where.areaZones[area] ~= nil
end

------------------------------------------------------------------------
-- Names
------------------------------------------------------------------------
local nameOf = {}   -- [area] = its name, or false when nobody names it
local byName        -- [name] = { area, ... }; built once the client answers
local byMap         -- [instance map id] = { area, ... }

function Where.Name(area)
    local name = nameOf[area]
    if name == nil then
        local map = type(C_Map) == "table" and C_Map or nil
        name = ns.ReadableString(map and ns.First(map.GetAreaInfo, area)) or Data.names[area] or false
        nameOf[area] = name
    end
    return name or nil
end

local function buildIndex()
    byName, byMap = {}, {}
    local named, unnamed = 0, 0
    local function add(area)
        local name = Where.Name(area)
        if name then
            named = named + 1
            byName[name] = byName[name] or {}
            table.insert(byName[name], area)
        else
            unnamed = unnamed + 1
        end
        local map = Data.maps[area]
        if map then
            byMap[map] = byMap[map] or {}
            table.insert(byMap[map], area)
        end
    end
    for area in pairs(Where.areaBiomes) do
        add(area)
    end
    for area in pairs(Where.areaZones) do
        if not Where.areaBiomes[area] then
            add(area)
        end
    end
    Where.stats.named, Where.stats.unnamed = named, unnamed
end

local function index()
    if not byName then
        buildIndex()
    end
    return byName, byMap
end

------------------------------------------------------------------------
-- Biome lists
------------------------------------------------------------------------
-- the biomes of a set { [key] = true }, in the order they are shown
function Where.Ordered(set)
    local out = {}
    for _, biome in ipairs(Data.biomes) do
        if set[biome.key] then
            out[#out + 1] = biome
        end
    end
    return out
end

-- "Forest, Snowy" (short = true) or "Forest and Grassland, Snowy", each in its colour
function Where.Text(set, short, plain)
    local parts = {}
    for _, biome in ipairs(Where.Ordered(set)) do
        local word = short and biome.short or biome.name
        if plain then
            parts[#parts + 1] = word
        else
            local c = Where.COLORS[biome.key] or { 1, 1, 1 }
            parts[#parts + 1] = string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255 + 0.5),
                math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5), word)
        end
    end
    return table.concat(parts, ", ")
end

local function collect(matched)
    local biomes, zones = {}, {}
    for area in pairs(matched) do
        for _, key in ipairs(Where.areaBiomes[area] or {}) do
            biomes[key] = true
        end
        for _, group in ipairs(Where.areaZones[area] or {}) do
            zones[group] = true
        end
    end
    return biomes, zones
end

local function signature(biomes, zones)
    local parts = {}
    for key in pairs(biomes) do
        parts[#parts + 1] = key
    end
    for group in pairs(zones) do
        parts[#parts + 1] = tostring(group)
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

------------------------------------------------------------------------
-- Where you stand
------------------------------------------------------------------------
local function zoneText(fn)
    return ns.ReadableString(ns.First(fn))
end

-- the instance map you are in, or nil out in the world
local function instanceMap()
    if type(IsInInstance) ~= "function" or type(GetInstanceInfo) ~= "function" then
        return nil
    end
    local inside = ns.First(IsInInstance)
    if inside ~= true then
        return nil
    end
    local ok, _, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
    if not ok then
        return nil
    end
    return ns.ReadableNumber(id)
end

-- the areas the map says lie under your feet
local function areasAtPosition()
    local map, explore = type(C_Map) == "table" and C_Map or nil, C_MapExplorationInfo
    if not map or type(explore) ~= "table" then
        return nil
    end
    local mapID = ns.ReadableNumber(ns.First(map.GetBestMapForUnit, "player"))
    if not mapID then
        return nil
    end
    local position = ns.First(map.GetPlayerMapPosition, mapID, "player")
    if type(position) ~= "table" then
        return nil
    end
    local areas = ns.First(explore.GetExploredAreaIDsAtPosition, mapID, position)
    if type(areas) ~= "table" then
        return nil
    end
    return areas
end

function Where:Read()
    local names, maps = index()
    local zone, zone2, sub = zoneText(GetRealZoneText), zoneText(GetZoneText), zoneText(GetSubZoneText)
    local matched = {}
    for _, name in ipairs({ zone or false, zone2 or false }) do
        for _, area in ipairs(name and names[name] or {}) do
            if not Data.parents[area] then
                matched[area] = "zone"
            end
        end
    end
    for _, area in ipairs(sub and names[sub] or {}) do
        local parent = Data.parents[area]
        local parentName = parent and Where.Name(parent)
        -- a sub-zone counts in its own zone; one whose zone nobody names counts by its name alone
        if not parent or not parentName or parentName == zone or parentName == zone2 then
            matched[area] = matched[area] or "sub"
        end
    end
    local instance = instanceMap()
    for _, area in ipairs(instance and maps[instance] or {}) do
        matched[area] = matched[area] or "instance"
    end
    for _, area in ipairs(areasAtPosition() or {}) do
        if not ns.IsSecret(area) and known(area) then
            matched[area] = matched[area] or "position"
        end
    end
    local biomes, zones = collect(matched)
    self.stats.reads = self.stats.reads + 1
    return {
        zone = zone, zone2 = zone2, sub = sub, instance = instance,
        areas = matched, biomes = biomes, zones = zones, signature = signature(biomes, zones),
    }
end

-- read again; say so when the answer changed
function Where:Update()
    local now = self:Read()
    local before = self.here
    self.here = now
    if now.signature ~= before.signature then
        self.stats.changes = self.stats.changes + 1
        ns:Log("biome", { zone = now.zone or false, sub = now.sub or false, is = now.signature })
        ns:Fire("BIOME_CHANGED")
    end
end

------------------------------------------------------------------------
-- What a map shows
------------------------------------------------------------------------
-- { name, biomes = { [key] = true }, parts = { { name, biomes }, ... } } for a map id, or nil. A cave's
-- or a floor's map is read as the zone it lies in. "parts" are the places inside that add a biome.
function Where:OfMap(mapID)
    local map = type(C_Map) == "table" and C_Map or nil
    if not map or type(mapID) ~= "number" then
        return nil
    end
    local names = index()
    for _ = 1, 4 do
        local info = ns.First(map.GetMapInfo, mapID)
        if type(info) ~= "table" then
            return nil
        end
        local name = ns.ReadableString(info.name)
        local areas = name and names[name]
        if areas then
            local matched, isZone = {}, {}
            for _, area in ipairs(areas) do
                matched[area] = true
                if not Data.parents[area] then
                    isZone[area] = true
                end
            end
            local biomes = collect(matched)
            local parts = {}
            for area, parent in pairs(Data.parents) do
                if isZone[parent] and Where.areaBiomes[area] then
                    local extra, any = {}, false
                    for _, key in ipairs(Where.areaBiomes[area]) do
                        if not biomes[key] then
                            extra[key], any = true, true
                        end
                    end
                    local partName = any and Where.Name(area)
                    if partName then
                        parts[#parts + 1] = { name = partName, biomes = extra }
                    end
                end
            end
            table.sort(parts, function(a, b) return a.name < b.name end)
            return { name = name, biomes = biomes, parts = parts }
        end
        local parent = ns.ReadableNumber(info.parentMapID)
        if not parent or parent == 0 then
            return nil
        end
        mapID = parent
    end
    return nil
end

-- the places of a biome, by name, for '/biome zones'
function Where:Places(key)
    local biome = self.byKey[key]
    if not biome then
        return nil
    end
    local seen, out = {}, {}
    for _, area in ipairs(biome.areas) do
        local name = Where.Name(area)
        if name and not seen[name] then
            seen[name] = true
            out[#out + 1] = name
        end
    end
    table.sort(out)
    return out, biome
end

-- the biome a word means: its key, a word of its name ("snowy", "forest", "cavern", "city")
function Where:Find(word)
    word = string.lower(word or "")
    if word == "" then
        return nil
    end
    for _, biome in ipairs(Data.biomes) do
        if biome.key == word or string.lower(biome.short) == word then
            return biome.key
        end
    end
    for _, biome in ipairs(Data.biomes) do
        if string.find(string.lower(biome.name), word, 1, true) then
            return biome.key
        end
    end
    return nil
end

------------------------------------------------------------------------
-- Wiring
------------------------------------------------------------------------
local function update()
    Where:Update()
end

ns:Listen("LOGIN", update)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do
    ns:On(event, update)
end

ns:RegisterCommand("zones", "<biome>: the places of a biome ('/biome zones snowy')", function(rest)
    local key = Where:Find(rest)
    if not key then
        local words = {}
        for _, biome in ipairs(Data.biomes) do
            words[#words + 1] = string.lower(biome.short)
        end
        ns:Print("which biome? " .. table.concat(words, ", ") .. ".")
        return
    end
    local places = Where:Places(key)
    if #places == 0 then
        ns:Print(Where.Text({ [key] = true }) .. ": the game names no such place yet.")
        return
    end
    ns:Print(Where.Text({ [key] = true }) .. " (" .. #places .. "): " .. table.concat(places, ", ") .. ".")
end)

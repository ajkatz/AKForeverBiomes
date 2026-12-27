-- A small public table for other addons: AKForeverBiomesAPI. It answers what this addon already knows -
-- which biomes the place you stand in belongs to, and where a piece of gear's bonus counts - so that
-- another addon need not carry a second copy of the game's tables. (Loadout Lab Forever asks it which of
-- your pieces is boosted where.) Read-only: nothing here changes anything.
--
--   AKForeverBiomesAPI.version                    1
--   .Here()            -> { biomes = { snowy = true }, zones = { [9071] = true } }   (a copy)
--   .Biomes()          -> { { key = "snowy", name = "Snowy", short = "Snowy" }, ... }  the biomes that
--                         have a place in the game, in the order they are shown
--   .Item(item, lines) -> nil for gear whose bonus does not depend on the place; else a list of parts,
--                         { where = { "snowy", 9071, ... }, set = nil | { name, need, items } }.
--                         `lines`: the item's tooltip lines, when the caller has them (an item the tables
--                         do not know is read from its words).
--   .Counts(where, place) -> does a part's `where` count in `place` ({ biomes = {...}, zones = {...} })?
--   .OnChange(fn)      -> fn() after the place you stand in changed
--   .Area(area)        -> the place an area is, by its id in the game's tables (a raid, a dungeon, a
--                         zone): { biomes = {...}, zones = {...} } like Here(); nil for an area no list
--                         names. (Loadout Lab Forever: a set for a raid counts the raid's place, not the
--                         one you stand in.)
local _, ns = ...

local Data = ns.Data

local function copy(set)
    local out = {}
    for key, value in pairs(set) do
        out[key] = value
    end
    return out
end

local api = { version = 1 }

function api.Here()
    local here = ns.Where.here
    return { biomes = copy(here.biomes), zones = copy(here.zones) }
end

function api.Area(area)
    if ns.IsSecret(area) or type(area) ~= "number" then
        return nil
    end
    local keys, groups = ns.Where.areaBiomes[area], ns.Where.areaZones[area]
    if not keys and not groups then
        return nil
    end
    local place = { biomes = {}, zones = {} }
    for _, key in ipairs(keys or {}) do
        place.biomes[key] = true
    end
    for _, group in ipairs(groups or {}) do
        place.zones[group] = true
    end
    return place
end

function api.Biomes()
    local list = {}
    for _, biome in ipairs(Data.biomes) do
        if #biome.areas > 0 then
            list[#list + 1] = { key = biome.key, name = biome.name, short = biome.short }
        end
    end
    return list
end

function api.Item(item, lines)
    if ns.IsSecret(item) or type(item) ~= "number" then
        return nil
    end
    if ns.IsSecret(lines) or type(lines) ~= "table" then
        lines = nil
    end
    local state = ns.Gear:State(item, lines)
    if not state then
        return nil
    end
    local parts = {}
    for _, part in ipairs(state.parts) do
        local where = {}
        for index, entry in ipairs(part.where) do
            where[index] = entry
        end
        parts[#parts + 1] = {
            where = where,
            set = part.set and { name = part.set.name, need = part.set.need, items = copy(part.set.items) } or nil,
        }
    end
    return parts
end

function api.Counts(where, place)
    if type(where) ~= "table" or type(place) ~= "table" then
        return false
    end
    local biomes = type(place.biomes) == "table" and place.biomes or {}
    local zones = type(place.zones) == "table" and place.zones or {}
    for _, entry in ipairs(where) do
        if type(entry) == "string" then
            if biomes[entry] then
                return true
            end
        elseif zones[entry] then
            return true
        end
    end
    return false
end

function api.OnChange(fn)
    if type(fn) == "function" then
        ns:Listen("BIOME_CHANGED", fn)
    end
end

_G.AKForeverBiomesAPI = api

-- Diagnostics: '/biome diag' writes a report into the saved file - what the client said about where you
-- stand (zone names, the instance map, the areas under your feet), which areas and biomes that made,
-- which of the data's areas the client names, what your gear was read as (and what the tooltips of gear
-- the tables do not know said), what is drawn, every error. Nothing in it is a frame; every value is
-- checked before it is copied so that a secret cannot poison the file. The same report is written at
-- logout.
local _, ns = ...

local Diagnostics = {}
ns.Diagnostics = Diagnostics

local function sanitize(value, depth)
    depth = depth or 0
    if ns.IsSecret(value) then
        return "<secret>"
    end
    local kind = type(value)
    if kind == "table" then
        if depth >= 7 then
            return "<too deep>"
        end
        if type(value.GetObjectType) == "function" then
            return "<frame>"
        end
        local copy = {}
        for k, v in pairs(value) do
            local key = k
            if ns.IsSecret(k) then
                key = "<secret key>"
            elseif type(k) ~= "string" and type(k) ~= "number" then
                key = tostring(k)
            end
            copy[key] = sanitize(v, depth + 1)
        end
        return copy
    elseif kind == "string" or kind == "number" or kind == "boolean" then
        return value
    elseif kind == "nil" then
        return nil
    end
    return "<" .. kind .. ">"
end
Diagnostics.Sanitize = sanitize

local function has(fn)
    return type(fn) == "function"
end

-- one raw answer of the client as a word
local function answer(fn, ...)
    if not has(fn) then
        return "no such function"
    end
    local ok, value = pcall(fn, ...)
    if not ok then
        return "error"
    end
    if ns.IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

local function gearList(entries)
    local out = {}
    for _, entry in ipairs(entries) do
        local parts = {}
        for index, part in ipairs(entry.state.parts) do
            parts[index] = {
                words = (ns.Gear.Describe(part)),
                source = part.source,
                here = part.here,
                active = part.active,
                worn = part.worn or false,
                need = part.need or false,
            }
        end
        out[#out + 1] = { item = entry.item, name = ns.Gear.Name(entry.item), active = entry.active, parts = parts }
    end
    return out
end

function Diagnostics:Collect()
    local map = type(C_Map) == "table" and C_Map or {}
    local build
    if has(GetBuildInfo) then
        local info = ns.Readable(GetBuildInfo)
        build = info and (tostring(info[1]) .. "." .. tostring(info[2])) or "unreadable"
    end
    local here = ns.Where.here
    local carried = ns.Gear:Carried()
    local unnamed = {}
    for _, biome in ipairs(ns.Data.biomes) do
        for _, area in ipairs(biome.areas) do
            if not ns.Where.Name(area) then
                unnamed[#unnamed + 1] = area
            end
        end
    end
    local scanned = {}
    for item, keys in pairs(ns.Gear.scanned) do
        if keys then
            scanned[item] = { name = ns.Gear.Name(item), biomes = table.concat(keys, ",") }
        end
    end
    return {
        addonVersion = ns.version,
        build = build or "no GetBuildInfo",
        at = (type(time) == "function" and time()) or 0,
        savedState = ns.savedStateSource,
        data = { readOn = ns.Data.readOn, build = ns.Data.build },
        options = sanitize(ns.db and ns.db.options) or {},
        client = {
            realZone = answer(GetRealZoneText),
            zone = answer(GetZoneText),
            subZone = answer(GetSubZoneText),
            minimapZone = answer(GetMinimapZoneText),
            inInstance = answer(IsInInstance),
            bestMap = answer(map.GetBestMapForUnit, "player"),
            GetAreaInfo = has(map.GetAreaInfo),
            GetExploredAreaIDsAtPosition = type(C_MapExplorationInfo) == "table"
                and has(C_MapExplorationInfo.GetExploredAreaIDsAtPosition) or false,
            GetItemByID = type(C_TooltipInfo) == "table" and has(C_TooltipInfo.GetItemByID) or false,
            tooltipHook = ns.Tooltip.hooked,
            bagHook = ns.Marks.hooked,
            mapEvents = ns.Display.listening(),
        },
        where = {
            zone = here.zone or false,
            zone2 = here.zone2 or false,
            sub = here.sub or false,
            instance = here.instance or false,
            areas = sanitize(here.areas),          -- [area] = how it was matched
            biomes = ns.Where.Text(here.biomes, false, true),
            zoneLists = sanitize(here.zones),
            stats = sanitize(ns.Where.stats),
            unnamedAreas = unnamed,
        },
        display = {
            banner = ns.Display.bannerText or false,
            place = ns.Display.Place and ns.Display.Place() or false,
            shape = ns.Display.Shape and ns.Display.Shape() or false, -- grow, rows (0: one row), rows drawn
            second = { -- the second banner: whether it is on, its words, where it sits, its shape
                on = ns:GetOption("second") == true,
                text = ns.Display.secondText or false,
                place = ns.Display.Place and ns.Display.Place("second") or false,
                shape = ns.Display.Shape and ns.Display.Shape("second") or false,
            },
            motion = ns:GetOption("motion") ~= false,
            map = ns.Display.mapText or false,
            mapID = ns.Display.mapID or false,
            mapPlace = ns.Display.mapPlace or false, -- "inside" the map (full-screen) / "under" its small window
            stats = sanitize(ns.Display.stats),
        },
        gear = {
            worn = gearList(carried.worn),
            bags = gearList(carried.bags),
            fromTooltips = scanned,
            stats = sanitize(ns.Gear.stats),
        },
        marks = sanitize(ns.Marks.stats),
        tooltip = sanitize(ns.Tooltip.stats),
        errors = sanitize(ns.errors),
        blockedActions = sanitize(ns.blockedActions),
        unknownEvents = sanitize(ns.unknownEvents),
        log = sanitize(ns.sessionLog),
    }
end

function Diagnostics:Save()
    if not ns.db then
        return nil
    end
    local report = self:Collect()
    ns.db.report = report
    return report
end

ns:RegisterCommand("diag", "write a report into the saved file (read after /reload)", function()
    local report = Diagnostics:Save()
    if not report then
        ns:Print("nothing to write to: the saved table is not there yet.")
        return
    end
    local errors = 0
    for _ in pairs(ns.errors) do
        errors = errors + 1
    end
    ns:Print("report written: " .. (report.where.biomes ~= "" and report.where.biomes or "no biome") .. " here, "
        .. errors .. " error" .. (errors == 1 and "" or "s") .. ". /reload saves it to disk.")
end)

ns:On("PLAYER_LOGOUT", function()
    ns.SafeCall(Diagnostics.Save, Diagnostics)
end)

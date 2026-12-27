-- AKForeverBiomes core: namespace, safe calls, event dispatch, message bus, saved variables, session log
-- and slash commands.
--
-- The mission of this addon family, built for the WoW: Forever game mode: minimalistic UI additions that
-- bring out the utility Blizzard's UI does not give - minimal in nature, no Lua errors, always smooth. So:
-- nothing runs on a timer of its own, every entry point goes through ns.SafeCall, and every error is kept
-- for /biome diag.
--
-- What this addon is for: Forever's gear can be stronger "in Snowy areas", "in Forest and Grassland
-- areas" ... and the game never says which of those the ground under your feet is. This addon says it -
-- under the minimap for where you stand, on the world map for the zone you look at - and marks the gear
-- whose bonus counts right here: in the bags, in the bank, on the character sheet, on the item's tooltip.
--
-- House rules: it only READS the game (zone names, the bags' contents, tooltips' lines). Nothing of
-- Blizzard's is re-parented, hidden, resized or scripted; no method of a Blizzard frame is hooked; what
-- it draws are frames of its own. Whatever the client hands over may be a secret value and is checked
-- before it is looked at.
local ADDON_NAME, ns = ...

ns.name = ADDON_NAME

local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.version = (getMetadata and getMetadata(ADDON_NAME, "Version")) or "dev"
if string.find(ns.version, "@", 1, true) then
    ns.version = "dev" -- a working copy: the packager has not replaced the @project-version@ token
end
ns.version = (string.gsub(ns.version, "^v", ""))

local PRINT_PREFIX = "|cff7fd77fAKForeverBiomes|r: "

function ns:Print(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = tostring((select(i, ...)))
    end
    print(PRINT_PREFIX .. table.concat(parts, " "))
end

------------------------------------------------------------------------
-- Secret values. WoW: Forever runs the Midnight-era API, where some values handed to addons may be
-- held but not inspected: a value is asked whether it is secret BEFORE it is compared with anything.
------------------------------------------------------------------------
local issecret = type(issecretvalue) == "function" and issecretvalue or nil

function ns.IsSecret(value)
    if issecret then
        return issecret(value) and true or false
    end
    return false
end

function ns.AnySecret(...)
    for i = 1, select("#", ...) do
        if ns.IsSecret((select(i, ...))) then
            return true
        end
    end
    return false
end

-- The results of a getter as a list - or nil when the call failed or any result is secret.
function ns.Readable(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if not ok or ns.AnySecret(a, b, c, d, e, f) then
        return nil
    end
    return { a, b, c, d, e, f }
end

-- The first result of a getter, or nil when the call failed or that result is secret.
function ns.First(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if not ok or ns.IsSecret(value) then
        return nil
    end
    return value
end

-- A string the addon may look at: not nil, not empty, not a secret value.
function ns.ReadableString(value)
    if ns.IsSecret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

-- A number the addon may look at.
function ns.ReadableNumber(value)
    if ns.IsSecret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

------------------------------------------------------------------------
-- Safe calls: every distinct error is kept for /biome diag.
------------------------------------------------------------------------
ns.errors = {}

local function onError(err)
    err = tostring(err)
    local seen = ns.errors[err]
    ns.errors[err] = (seen or 0) + 1
    if not seen then
        local handler = geterrorhandler and geterrorhandler()
        if handler then
            handler(err)
        end
    end
    return err
end

function ns.SafeCall(fn, ...)
    return xpcall(fn, onError, ...)
end

------------------------------------------------------------------------
-- Session log (ring buffer), saved with /biome diag and on logout
------------------------------------------------------------------------
local LOG_MAX = 60
ns.sessionLog = {}

function ns:Log(kind, data)
    local log = ns.sessionLog
    log[#log + 1] = {
        t = math.floor(GetTime() * 1000) / 1000,
        k = kind,
        d = data,
    }
    if #log > LOG_MAX then
        table.remove(log, 1)
    end
end

------------------------------------------------------------------------
-- Internal message bus
------------------------------------------------------------------------
local listeners = {}

function ns:Listen(message, fn)
    listeners[message] = listeners[message] or {}
    table.insert(listeners[message], fn)
end

function ns:Fire(message, ...)
    local list = listeners[message]
    if not list then
        return
    end
    for i = 1, #list do
        ns.SafeCall(list[i], ...)
    end
end

------------------------------------------------------------------------
-- Game events: one frame, handlers per event, every handler in a SafeCall
------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}
ns.unknownEvents = {}

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then
        return
    end
    for i = 1, #list do
        ns.SafeCall(list[i], event, ...)
    end
end)

function ns:On(event, fn)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
            ns.unknownEvents[event] = true
        end
    end
    table.insert(eventHandlers[event], fn)
end

-- "Interface action failed because of an AddOn": whoever is named, it is written down (every addon hears
-- the event for every addon).
ns.blockedActions = {}
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    ns:On(event, function(_, addonName, functionName)
        local entry = {
            event = event,
            addon = ns.ReadableString(addonName) or "?",
            fn = ns.ReadableString(functionName) or "?",
            combat = type(InCombatLockdown) == "function" and InCombatLockdown() and true or false,
        }
        entry.ours = entry.addon == ADDON_NAME
        if #ns.blockedActions < 20 then
            ns.blockedActions[#ns.blockedActions + 1] = entry
        end
        ns:Log("action_blocked", entry)
    end)
end

------------------------------------------------------------------------
-- Saved variables: ONE account-wide table - the settings and the last report. Nothing is kept per
-- character: where you stand and what you carry are asked afresh.
------------------------------------------------------------------------
local OPTION_DEFAULTS = {
    minimap = true,   -- the line under the minimap
    second = false,   -- a second copy of that line, to put anywhere else on the screen
    grow = "middle",  -- which way the line grows when its words get longer: middle | right | left
    rows = 0,         -- the most biomes it puts in one row (0: no limit, one row)
    grow2 = "middle", -- the same two, for the second line
    rows2 = 0,
    map = true,       -- the label on the world map
    bags = true,      -- borders in the bag windows
    bank = true,      -- borders in the bank window
    character = true, -- borders on the character sheet
    tooltip = true,   -- the line on an item's tooltip
    motion = true,    -- the moving parts: the glow on boosted gear, the fade of the line under the minimap
}
ns.OPTION_DEFAULTS = OPTION_DEFAULTS

local function initDB()
    if type(AKForeverBiomesDB) ~= "table" then
        AKForeverBiomesDB = {}
        ns.savedStateSource = "none (first run, or the client did not load it)"
    else
        ns.savedStateSource = "client"
    end
    local db = AKForeverBiomesDB
    db.schema = 1
    db.loads = (db.loads or 0) + 1
    db.options = type(db.options) == "table" and db.options or {}
    ns.db = db
end

function ns:GetOption(key)
    local options = ns.db and ns.db.options
    local value = options and options[key]
    if value == nil then
        return OPTION_DEFAULTS[key]
    end
    return value
end

function ns:SetOption(key, value)
    ns.db.options[key] = value
    ns:Fire("OPTION_CHANGED", key, value)
end

------------------------------------------------------------------------
-- Slash commands: modules register their own sub-commands; '/biome' alone says where you stand
------------------------------------------------------------------------
local commands, commandOrder = {}, {}

function ns:RegisterCommand(name, help, fn)
    commands[name] = { help = help, fn = fn }
    commandOrder[#commandOrder + 1] = name
end

local function help()
    ns:Print("v" .. ns.version .. " commands:")
    print("   |cffffd100/biome|r - the biomes where you stand, and your gear that is boosted there")
    for _, commandName in ipairs(commandOrder) do
        print("   |cffffd100/biome " .. commandName .. "|r - " .. commands[commandName].help)
    end
end

-- '/biome' and '/biomes' are the commands; the two longer spellings answer too and are written nowhere
SLASH_AKFOREVERBIOMES1 = "/biome"
SLASH_AKFOREVERBIOMES2 = "/biomes"
SLASH_AKFOREVERBIOMES3 = "/akbiome"
SLASH_AKFOREVERBIOMES4 = "/akforeverbiomes"
SlashCmdList["AKFOREVERBIOMES"] = function(message)
    local name, rest = string.match(message or "", "^%s*(%S*)%s*(.-)%s*$")
    local command = commands[string.lower(name or "")]
    if command then
        ns.SafeCall(command.fn, rest or "")
        return
    end
    if (name or "") == "" and ns.Status then
        ns.SafeCall(ns.Status)
        return
    end
    help()
end

-- the switches: '/biome minimap off', '/biome bags on' ...
local SWITCHES = {
    { "minimap", "the line under the minimap" },
    { "second", "a second banner to Shift-drag anywhere (it starts under the target frame)" },
    { "map", "the label on the world map" },
    { "bags", "the borders in the bags" },
    { "bank", "the borders in the bank" },
    { "character", "the borders on the character sheet" },
    { "tooltip", "the line on an item's tooltip" },
    { "motion", "the moving parts - the glow on boosted gear, the fade of the line under the minimap (off: all still)" },
}
for _, switch in ipairs(SWITCHES) do
    local key, what = switch[1], switch[2]
    ns:RegisterCommand(key, "on | off: " .. what, function(rest)
        local word = string.lower(rest or "")
        if word == "on" or word == "off" then
            ns:SetOption(key, word == "on")
        elseif word ~= "" then
            ns:Print("'/biome " .. key .. " on' or '/biome " .. key .. " off'.")
            return
        end
        ns:Print(what .. ": " .. (ns:GetOption(key) and "on" or "off") .. ".")
    end)
end

------------------------------------------------------------------------
-- Lifecycle
------------------------------------------------------------------------
ns:On("ADDON_LOADED", function(_, addonName)
    if addonName == ADDON_NAME then
        initDB()
    else
        ns:Fire("OTHER_ADDON_LOADED", ns.ReadableString(addonName))
    end
end)

ns:On("PLAYER_LOGIN", function()
    if not ns.db then
        initDB() -- (a client that never said ADDON_LOADED for us)
    end
    ns:Log("login", { version = ns.version, loads = ns.db and ns.db.loads, savedState = ns.savedStateSource })
    ns:Fire("LOGIN")
end)

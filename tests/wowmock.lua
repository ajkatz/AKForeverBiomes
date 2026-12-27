-- Stand-in for the WoW client, enough to run AKForeverBiomes under a plain Lua interpreter. Same design as
-- the other addons' mocks. What it models of Blizzard's side:
--
--  * widgets: frames, textures, font strings, a tooltip - only the methods the addon uses. A frame the
--    mock makes as BLIZZARD'S (the minimap, the world map, bag windows and their item buttons, the bank
--    panel, the character sheet) counts every question the addon asks it (Mock.reads) and records every
--    change the addon tries to make to it as a violation (Mock.violations): this addon only reads;
--  * the world: zone / sub-zone names, the instance you are in, the areas under your feet, area names
--    (C_Map.GetAreaInfo - in English, or renamed as another language's client would), world map ids;
--  * items: what is worn, the bags, the bank's tab, which items are gear, their tooltips' lines;
--  * Blizzard's bag layout function (a global, post-hooked by the addon), EventRegistry, the tooltip
--    post-call hook, events, slash commands, saved variables, one-shot timers, secret values.
--
-- The addon's files run in an environment with the game's Lua 5.1 table library (no table.unpack, a
-- global unpack), so that a 5.4-only call fails here before it fails in the game.
-- Not loaded by the game (not in the .toc).
local Mock = {}

local REAL_PRINT = print
local ADDON = "AKForeverBiomes"
local FILES = { "Core.lua", "Data.lua", "Where.lua", "Gear.lua", "Api.lua", "Display.lua", "Marks.lua", "Tooltip.lua", "Diagnostics.lua" }

Mock.SECRET = setmetatable({}, { __tostring = function() return "<SECRET>" end })
Mock.realPrint = REAL_PRINT

local function isSecret(value)
    return value == Mock.SECRET
end

------------------------------------------------------------------------
-- Widgets
------------------------------------------------------------------------
local methods = {}
local newWidget
local asBlizzard = 0

-- what changes a frame: on one of Blizzard's, from addon code, each is a violation
local MUTATORS = {
    SetSize = true, SetWidth = true, SetHeight = true, SetPoint = true, ClearAllPoints = true, SetAllPoints = true,
    Show = true, Hide = true, SetShown = true, SetParent = true, SetScript = true, HookScript = true,
    SetFrameStrata = true, SetFrameLevel = true, SetAlpha = true, SetScale = true, EnableMouse = true,
    SetText = true, SetOwner = true, RegisterEvent = true, UnregisterEvent = true, SetID = true,
}

function methods.GetObjectType(self) return self.__kind end
function methods.SetSize(self, w, h) self.__width, self.__height = w, h end
function methods.SetWidth(self, w) self.__width = w end
function methods.SetHeight(self, h) self.__height = h end
function methods.GetWidth(self) return self.__width or 0 end
function methods.GetHeight(self) return self.__height or 0 end
function methods.SetPoint(self, point, rel, relPoint, x, y) self.__points[#self.__points + 1] = { point, rel, relPoint, x, y } end
function methods.GetPoint(self, index)
    local p = self.__points[index or 1]
    if not p then return nil end
    return p[1], p[2], p[3], p[4], p[5]
end
function methods.ClearAllPoints(self) self.__points = {} end
function methods.SetAllPoints(self, other) self.__points = { { "ALL", other } } end
function methods.Show(self)
    local was = self:IsVisible()
    self.__shown = true
    if not was and self:IsVisible() then Mock.becameVisible(self) end
end
-- hiding a frame stops every animation of what is inside it (the client does; nothing restarts them)
function methods.Hide(self)
    self.__shown = false
    for _, widget in ipairs(Mock.frames) do
        if widget.__playing then
            local owner = widget.__parent
            while owner do
                if owner == self then
                    widget.__playing = false
                    break
                end
                owner = owner.__parent
            end
        end
    end
end
function methods.SetShown(self, shown) if shown then self:Show() else self:Hide() end end
function methods.IsShown(self)
    if self.__secretShown then return Mock.SECRET end
    return self.__shown
end
function methods.IsVisible(self)
    local frame = self
    while frame do
        if not frame.__shown then return false end
        frame = frame.__parent
    end
    return true
end
function methods.SetParent(self, parent) self.__parent = parent end
function methods.GetParent(self) return self.__parent end
-- moving a frame with the mouse: Mock.drag says where it was dropped
function methods.SetMovable(self, on) self.__movable = on end
function methods.SetClampedToScreen(self, on) self.__clamped = on end
function methods.RegisterForDrag(self, button) self.__dragButton = button end
function methods.StartMoving(self)
    if not self.__movable then error("StartMoving on a frame that is not movable") end
    self.__moving = true
end
function methods.StopMovingOrSizing(self) self.__moving = false end
-- the middle of a frame and its bottom edge on the screen (the screen itself: 1024 x 768)
function methods.GetCenter(self)
    if self.__center then return self.__center[1], self.__center[2] end
    if not self.__parent then return (self.__width or 0) / 2, (self.__height or 0) / 2 end
    local point = self.__points[1]
    if point and point[1] == "BOTTOM" and point[3] == "BOTTOM" and point[2] and not point[2].__parent then
        return (point[2].__width or 0) / 2 + (point[4] or 0), (point[5] or 0) + (self.__height or 0) / 2
    end
    -- hung under another frame: its top on that frame's bottom edge
    if point and point[1] == "TOP" and point[3] == "BOTTOM" and point[2] and point[2].__center then
        local other = point[2]
        return other.__center[1] + (point[4] or 0),
            other.__center[2] - (other.__height or 0) / 2 + (point[5] or 0) - (self.__height or 0) / 2
    end
    return nil
end
function methods.GetBottom(self)
    if self.__center then return self.__center[2] - (self.__height or 0) / 2 end
    if not self.__parent then return 0 end
    local point = self.__points[1]
    return point and point[1] == "BOTTOM" and (point[5] or 0) or nil
end
function methods.SetFrameStrata(self, s) self.__strata = s end
function methods.SetFrameLevel(self, level) self.__level = level end
function methods.GetFrameLevel(self) return self.__level or 1 end
function methods.SetAlpha(self, a) self.__alpha = a end
function methods.GetAlpha(self) return self.__alpha or 1 end
function methods.EnableMouse(self, on) self.__mouse = on end
function methods.SetJustifyH(self) end
function methods.SetColorTexture(self, r, g, b, a) self.__color = { r, g, b, a } end
function methods.CreateTexture(self, name) return newWidget("Texture", name, self) end
function methods.CreateFontString(self, name, layer, font)
    local fs = newWidget("FontString", name, self)
    fs.__font = font
    return fs
end
-- what a texture / font string is drawn with
function methods.SetTextColor(self, r, g, b, a) self.__textColor = { r, g, b, a } end
function methods.SetTexture(self, texture) self.__texture = texture end
function methods.SetTexCoord(self, ...) self.__coords = { ... } end
function methods.SetVertexColor(self, r, g, b, a) self.__vertex = { r, g, b, a } end
function methods.SetGradient(self, orientation, from, to) self.__gradient = { orientation, from, to } end
function methods.SetRotation(self, radians) self.__rotation = radians end
local function createAnimationGroup(self) return newWidget("AnimationGroup", nil, self) end
-- animations: the mock only counts how often a group was played
function methods.CreateAnimation(self, kind) return newWidget(kind, nil, self) end
function methods.SetFromAlpha(self, a) self.__fromAlpha = a end
function methods.SetToAlpha(self, a) self.__toAlpha = a end
function methods.SetDuration(self, seconds) self.__duration = seconds end
function methods.SetSmoothing(self, how) self.__smoothing = how end
function methods.Play(self) self.__plays = (self.__plays or 0) + 1; self.__playing = true end
function methods.Stop(self) self.__stops = (self.__stops or 0) + 1; self.__playing = false end
function methods.IsPlaying(self) return self.__playing == true end
function methods.SetLooping(self, how) self.__looping = how end
function methods.SetAtlas(self, atlas) self.__atlas = atlas end
function methods.SetBlendMode(self, mode) self.__blend = mode end
function methods.SetScript(self, name, fn) self.__scripts[name] = fn end
function methods.GetScript(self, name) return self.__scripts[name] end
function methods.HookScript(self, name, fn) self.__scripts[name] = fn end
function methods.SetText(self, t) self.__text = t end
function methods.GetText(self) return self.__text or "" end
function methods.GetStringWidth(self)
    local longest = 0
    for line in (Mock.plain(self.__text or "") .. "\n"):gmatch("(.-)\n") do
        longest = math.max(longest, #line * 6)
    end
    return longest
end
function methods.RegisterEvent(self, event)
    -- the client refuses these to addons with a popup, not an error: the mock makes it loud
    if event == "COMBAT_LOG_EVENT_UNFILTERED" or event == "COMBAT_LOG_EVENT" or event == "MINIMAP_PING" then
        error("forbidden event registered: " .. event)
    end
    self.__events[event] = true
end
function methods.GetID(self) return self.__id or 0 end
function methods.SetID(self, id) self.__id = id end
-- an item button of a bag window / of the bank
function methods.GetBagID(self) return self.__bag end
function methods.GetBankTabID(self) return self.__tab end
function methods.GetContainerSlotID(self) return self.__slot end
-- the world map
function methods.GetMapID(self) return self.__mapID end
-- a tooltip frame: what it was asked to show
function methods.SetOwner(self, owner, anchor) self.__owner, self.__anchor, self.__tipLines = owner, anchor, {} end
function methods.AddLine(self, line, r, g, b)
    self.__tipLines = self.__tipLines or {}
    self.__tipLines[#self.__tipLines + 1] = { text = line, r = r, g = g, b = b }
end
-- the mouse over a frame, and off it
function methods.Enter(self) if self.__scripts.OnEnter then self.__scripts.OnEnter(self) end end
function methods.Leave(self) if self.__scripts.OnLeave then self.__scripts.OnLeave(self) end end

local blizzardMeta = {
    __index = function(self, key)
        local method = methods[key]
        if type(method) ~= "function" then
            return method
        end
        return function(...)
            if asBlizzard == 0 then
                if MUTATORS[key] then
                    Mock.violations[#Mock.violations + 1] = (self.__name or self.__kind) .. ":" .. key
                else
                    Mock.reads = Mock.reads + 1
                end
            end
            return method(...)
        end
    end,
}

function newWidget(kind, name, parent, blizzard)
    local w = setmetatable({
        __kind = kind, __name = name, __parent = parent, __points = {}, __scripts = {}, __events = {}, __shown = true,
        __blizzard = blizzard or nil,
    }, blizzard and blizzardMeta or { __index = methods })
    if name then
        _G[name] = w
        Mock.named[name] = true
    end
    Mock.frames[#Mock.frames + 1] = w
    return w
end

-- a frame came on screen: its own OnShow, and that of every shown frame inside it
function Mock.becameVisible(frame)
    if frame.__scripts.OnShow then
        frame.__scripts.OnShow(frame)
    end
    for _, child in ipairs(Mock.frames) do
        if child.__parent == frame and child.__shown then
            Mock.becameVisible(child)
        end
    end
end

-- run something as Blizzard's own code would: changes to Blizzard's frames are theirs to make
function Mock.asBlizzard(fn, ...)
    asBlizzard = asBlizzard + 1
    local ok, err = pcall(fn, ...)
    asBlizzard = asBlizzard - 1
    if not ok then
        error(err, 0)
    end
end

local function blizzardFrame(kind, name, parent)
    return newWidget(kind, name, parent, true)
end
Mock.blizzardFrame = blizzardFrame

------------------------------------------------------------------------
-- Install: a fresh client. options: db (the saved table from an earlier session), version,
-- noMinimap, noTargetFrame, noWorldMap, noEventRegistry, noTooltipHook, noTimer, noExplore (no map exploration API),
-- noItemTooltips (no C_TooltipInfo), noBagHook (no UpdateContainerFrameAnchors)
------------------------------------------------------------------------
local GLOBALS = {}

local function global(name, value)
    _G[name] = value
    GLOBALS[name] = true
end

local SLOT_BUTTONS = {
    "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterShirtSlot", "CharacterChestSlot",
    "CharacterWaistSlot", "CharacterLegsSlot", "CharacterFeetSlot", "CharacterWristSlot", "CharacterHandsSlot",
    "CharacterFinger0Slot", "CharacterFinger1Slot", "CharacterTrinket0Slot", "CharacterTrinket1Slot",
    "CharacterBackSlot", "CharacterMainHandSlot", "CharacterSecondaryHandSlot", "CharacterRangedSlot",
    "CharacterTabardSlot",
}

function Mock.install(options)
    options = options or {}
    for name in pairs(Mock.named or {}) do
        _G[name] = nil
    end
    for name in pairs(GLOBALS) do
        _G[name] = nil
    end
    GLOBALS = {}
    Mock.named = {}
    Mock.frames, Mock.printed, Mock.errors, Mock.timers = {}, {}, {}, {}
    Mock.violations, Mock.reads = {}, 0
    Mock.hooks, Mock.callbacks, Mock.postCalls = {}, {}, {}
    asBlizzard = 0
    -- (a client whose frames cannot make animations has no such method at all)
    methods.CreateAnimationGroup = not options.noAnimations and createAnimationGroup or nil
    local state = {
        now = 1000, clock = 1796472000,
        zone = "Elwynn Forest", zone2 = nil, sub = "", -- what the zone calls answer (zone2: GetZoneText when it differs)
        instance = nil,          -- the instance map id you are in, or nil out in the world
        worldMap = nil,          -- the map id GetInstanceInfo gives out in the world (a continent's)
        positionAreas = nil,     -- the area ids the map says lie under your feet
        zoneMode = "ok",         -- "ok" | "secret" | "error": the zone name calls
        rename = {},             -- [area id] = the name this client's language gives it
        nameless = {},           -- [area id] = true: the client names no such area
        worn = {},               -- [slot] = item id
        bags = { [0] = {}, [1] = {}, [2] = {}, [3] = {}, [4] = {} }, -- [bag][slot] = item id
        bagSize = { [0] = 16, [1] = 0, [2] = 0, [3] = 0, [4] = 0 },
        bank = {},               -- [tab][slot] = item id
        items = {},              -- [item] = { name, equip, lines }: items the client knows beyond the addon's table
        maps = {},               -- [ui map id] = { name, parentMapID, mapType }
        bestMap = 1,
        coords = "0",            -- the CVar minimapShowPlayerCoords
        missingFiles = {},       -- [file name, lower case] = true: this client has no such file
        missingAtlas = {},       -- [atlas] = true: this client has no such atlas
        asked = { areaInfo = 0, itemByID = 0, file = 0 },
    }
    Mock.state = state

    global("AKForeverBiomesDB", options.db)
    global("print", function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = tostring((select(i, ...)))
        end
        Mock.printed[#Mock.printed + 1] = table.concat(parts, " ")
    end)
    global("issecretvalue", function(value)
        return isSecret(value)
    end)
    global("geterrorhandler", function()
        return function(err)
            Mock.errors[#Mock.errors + 1] = err
        end
    end)
    global("GetTime", function() return state.now end)
    global("time", function() return state.clock end)
    global("GetBuildInfo", function() return "1.60.1", "71309", "Dec 1 2026", 16001 end)
    global("InCombatLockdown", function() return false end)
    global("UIParent", newWidget("Frame", "UIParent"))
    UIParent.__width, UIParent.__height = 1024, 768
    global("IsShiftKeyDown", function() return state.shift == true end)
    global("CreateFrame", function(kind, name, parent)
        return newWidget(kind, name, parent)
    end)
    global("SlashCmdList", {})
    global("C_AddOns", { GetAddOnMetadata = function(_, field)
        if field == "Version" then
            return options.version or "@project-version@"
        end
    end })
    global("GetCVar", function(name)
        if name == "minimapShowPlayerCoords" then return state.coords end
        return nil
    end)
    if not options.noColor then
        global("CreateColor", function(r, g, b, a) return { r = r, g = g, b = b, a = a } end)
    end
    -- files: every path is there unless the scenario says a name is missing (state.missingFiles)
    if not options.noFileLookup then
        global("GetFileIDFromPath", function(path)
            state.asked.file = state.asked.file + 1
            local name = string.lower(tostring(path)):match("([^\\]+)$")
            if state.missingFiles[name] then return nil end
            return Mock.fileID(name)
        end)
    end
    if not options.noAtlas then
        global("C_Texture", { GetAtlasInfo = function(atlas)
            if state.missingAtlas[atlas] then return nil end
            return { width = 39, height = 39 }
        end })
    end
    if not options.noTimer then
        global("C_Timer", { After = function(seconds, fn) Mock.timers[#Mock.timers + 1] = { at = state.now + seconds, fn = fn } end })
    end

    -- the place
    local function zoneAnswer(value)
        return function()
            if state.zoneMode == "secret" then return Mock.SECRET end
            if state.zoneMode == "error" then error("zone text is not ready") end
            return value()
        end
    end
    global("GetRealZoneText", zoneAnswer(function() return state.zone end))
    global("GetZoneText", zoneAnswer(function() return state.zone2 or state.zone end))
    global("GetSubZoneText", zoneAnswer(function() return state.sub end))
    global("GetMinimapZoneText", zoneAnswer(function() return state.sub ~= "" and state.sub or state.zone end))
    global("IsInInstance", function() return state.instance ~= nil, state.instance and "party" or "none" end)
    global("GetInstanceInfo", function()
        return state.zone, state.instance and "party" or "none", 1, "Normal", 5, 0, false, state.instance or state.worldMap or 0
    end)
    global("C_Map", {
        GetAreaInfo = function(area)
            state.asked.areaInfo = state.asked.areaInfo + 1
            if state.nameless[area] then return nil end
            return state.rename[area] or Mock.ns.Data.names[area]
        end,
        GetBestMapForUnit = function() return state.bestMap end,
        GetPlayerMapPosition = function()
            if state.instance then return nil end -- no position inside an instance
            return { x = 0.5, y = 0.5 }
        end,
        GetMapInfo = function(mapID)
            local info = state.maps[mapID]
            if not info then return nil end
            return { mapID = mapID, name = info.name, parentMapID = info.parentMapID or 0, mapType = info.mapType or 3 }
        end,
    })
    if not options.noExplore then
        global("C_MapExplorationInfo", { GetExploredAreaIDsAtPosition = function() return state.positionAreas end })
    end

    -- items
    local function known(item)
        return state.items[item] or (Mock.ns.Data.items[item] and { name = "Table item " .. item, equip = "INVTYPE_TRINKET" })
            or Mock.setPiece(item)
    end
    global("GetInventoryItemID", function(_, slot) return state.worn[slot] end)
    global("C_Container", {
        GetContainerNumSlots = function(bag) return state.bagSize[bag] or (state.bank[bag] and 28) or 0 end,
        GetContainerItemID = function(bag, slot)
            local where = state.bags[bag] or state.bank[bag]
            return where and where[slot] or nil
        end,
    })
    global("C_Item", {
        GetItemInfoInstant = function(item)
            local info = known(item)
            if not info then return nil end
            return item, "Armor", "Miscellaneous", info.equip or "", 134400, 4, 0
        end,
        GetItemNameByID = function(item)
            local info = known(item)
            return info and info.name or nil
        end,
        GetItemInfo = function(item)
            local info = known(item)
            return info and info.name or nil
        end,
    })
    if not options.noItemTooltips then
        global("C_TooltipInfo", { GetItemByID = function(item)
            state.asked.itemByID = state.asked.itemByID + 1
            local info = state.items[item]
            if not info then return nil end
            return { id = item, type = 0, lines = Mock.lines(info) }
        end })
    end
    global("Enum", { TooltipDataType = { Item = 0, Spell = 1, Unit = 2 } })
    if not options.noTooltipHook then
        global("TooltipDataProcessor", { AddTooltipPostCall = function(kind, fn)
            Mock.postCalls[#Mock.postCalls + 1] = { kind = kind, fn = fn }
        end })
    end

    -- hooks: on a global function by name only. A hook on a method of a Blizzard frame is this family's
    -- "never" (it broke the method for Blizzard's own callers on build 70009): a violation here.
    global("hooksecurefunc", function(a, b, c)
        if type(a) == "string" then
            Mock.hooks[a] = Mock.hooks[a] or {}
            table.insert(Mock.hooks[a], b)
        else
            Mock.violations[#Mock.violations + 1] = "hooksecurefunc on a table: " .. tostring(b)
            local _ = c
        end
    end)
    if not options.noBagHook then
        global("UpdateContainerFrameAnchors", function()
            for _, fn in ipairs(Mock.hooks.UpdateContainerFrameAnchors or {}) do
                fn()
            end
        end)
    end
    if not options.noEventRegistry then
        global("EventRegistry", {
            RegisterCallback = function(_, event, fn, owner)
                Mock.callbacks[event] = Mock.callbacks[event] or {}
                table.insert(Mock.callbacks[event], { fn = fn, owner = owner })
            end,
        })
    end

    -- Blizzard's frames
    if not options.noMinimap then
        local cluster = blizzardFrame("Frame", "MinimapCluster", UIParent)
        local minimap = blizzardFrame("Minimap", "Minimap", cluster)
        minimap.__width, minimap.__height, minimap.__center = 198, 198, { 900, 640 } -- the top right corner
    end
    if not options.noTargetFrame then
        -- the target frame has its place on the screen whether or not there is a target (none: hidden)
        local target = blizzardFrame("Button", "TargetFrame", UIParent)
        target.__width, target.__height, target.__center = 232, 100, { 400, 680 } -- the top left, by the player's
        target.__shown = false
    end
    if not options.noWorldMap then
        local map = blizzardFrame("Frame", "WorldMapFrame", UIParent)
        map.__shown = false
        map.ScrollContainer = blizzardFrame("ScrollFrame", nil, map)
        map.__maximized = false -- the small window, until Mock.sizeMap(true)
        map.IsMaximized = function(self) return self.__maximized == true end
    end
    local combined = blizzardFrame("Frame", "ContainerFrameCombinedBags", UIParent)
    combined.__shown = false
    combined.Items = {}
    for index = 1, 6 do
        local window = blizzardFrame("Frame", "ContainerFrame" .. index, UIParent)
        window.__shown = false
        window.Items = {}
    end
    local paperDoll = blizzardFrame("Frame", "PaperDollFrame", UIParent)
    paperDoll.__shown = false
    for index, name in ipairs(SLOT_BUTTONS) do
        local button = blizzardFrame("ItemButton", name, paperDoll)
        button.__level = 5
        local _ = index
    end
    local bankPanel = blizzardFrame("Frame", "BankPanel", UIParent)
    bankPanel.__shown = false
    bankPanel.__buttons = {}
    bankPanel.itemButtonPool = {
        EnumerateActive = function()
            local index = 0
            return function()
                index = index + 1
                return bankPanel.__buttons[index]
            end
        end,
    }

    -- the addon's files, in the game's Lua 5.1 table library
    local gameTable = {}
    for k, v in pairs(table) do
        if k ~= "unpack" and k ~= "pack" and k ~= "move" then
            gameTable[k] = v
        end
    end
    local gameEnv = setmetatable({ table = gameTable, unpack = table.unpack }, {
        __index = _G,
        __newindex = function(_, k, v)
            _G[k] = v
            GLOBALS[k] = true
        end,
    })
    local ns = {}
    Mock.ns = ns
    local root = options.root or "."
    for _, file in ipairs(FILES) do
        local chunk, err = loadfile(root .. "/" .. file, "t", gameEnv)
        if not chunk then
            error("cannot load " .. file .. ": " .. tostring(err))
        end
        chunk(ADDON, ns)
    end
    return ns, state
end

-- an item of one of the data's sets, as the client knows it
function Mock.setPiece(item)
    for _, set in ipairs(Mock.ns.Data.sets) do
        for _, piece in ipairs(set.items) do
            if piece == item then
                return { name = set.name .. " piece " .. item, equip = "INVTYPE_CHEST" }
            end
        end
    end
    return nil
end

-- an item's tooltip lines as the client hands them over: strings, or { text, r, g, b }
function Mock.lines(info)
    local lines = { { leftText = info.name, leftColor = { r = 1, g = 1, b = 1 } } }
    for _, line in ipairs(info.lines or {}) do
        if type(line) == "table" then
            lines[#lines + 1] = { leftText = line[1], leftColor = { r = line[2], g = line[3], b = line[4] } }
        else
            lines[#lines + 1] = { leftText = line, leftColor = { r = 0, g = 1, b = 0 } }
        end
    end
    return lines
end

------------------------------------------------------------------------
-- The world moving
------------------------------------------------------------------------
function Mock.fire(event, ...)
    for _, frame in ipairs(Mock.frames) do
        if frame.__events[event] and frame.__scripts.OnEvent then
            frame.__scripts.OnEvent(frame, event, ...)
        end
    end
end

function Mock.login()
    Mock.fire("ADDON_LOADED", ADDON)
    Mock.fire("PLAYER_LOGIN")
    Mock.fire("PLAYER_ENTERING_WORLD", true, false)
end

function Mock.runTimers()
    local due, rest = {}, {}
    for _, timer in ipairs(Mock.timers) do
        if timer.at <= Mock.state.now then
            due[#due + 1] = timer
        else
            rest[#rest + 1] = timer
        end
    end
    Mock.timers = rest
    for _, timer in ipairs(due) do
        timer.fn()
    end
end

function Mock.advance(seconds)
    Mock.state.now = Mock.state.now + seconds
    Mock.state.clock = Mock.state.clock + seconds
    Mock.runTimers()
end

-- walk somewhere: the zone, the sub-zone, and optionally { instance = map id, areas = { ids under your
-- feet }, zone2 = what GetZoneText says when it differs, worldMap = the map id the client gives for a
-- place that is no instance }. event: which zone event the client fires.
function Mock.travel(zone, sub, extra, event)
    extra = extra or {}
    local state = Mock.state
    state.zone, state.sub = zone, sub or ""
    state.zone2, state.instance, state.positionAreas = extra.zone2, extra.instance, extra.areas
    state.worldMap = extra.worldMap
    Mock.fire(event or "ZONE_CHANGED_NEW_AREA")
end

function Mock.wear(slot, item)
    Mock.state.worn[slot] = item
    Mock.fire("PLAYER_EQUIPMENT_CHANGED", slot, item == nil)
end

function Mock.carry(bag, slot, item)
    Mock.state.bags[bag][slot] = item
    Mock.fire("BAG_UPDATE_DELAYED")
end

-- Blizzard lays the combined bag window out: a button per slot of the backpack, then its global
-- function that ends every layout
function Mock.openBags()
    local combined = _G.ContainerFrameCombinedBags
    Mock.asBlizzard(function()
        combined.Items = {}
        for bag = 0, 4 do
            for slot = 1, Mock.state.bagSize[bag] or 0 do
                local button = Mock.blizzardFrame("ItemButton", nil, combined)
                button.__bag, button.__id, button.__level = bag, slot, 10
                combined.Items[#combined.Items + 1] = button
            end
        end
        combined:Show()
    end)
    if _G.UpdateContainerFrameAnchors then
        _G.UpdateContainerFrameAnchors()
    end
end

function Mock.closeBags()
    Mock.asBlizzard(function()
        _G.ContainerFrameCombinedBags:Hide()
    end)
    if _G.UpdateContainerFrameAnchors then
        _G.UpdateContainerFrameAnchors()
    end
end

-- the bank window showing one tab: tab id, { [slot] = item }
function Mock.openBank(tab, contents)
    local panel = _G.BankPanel
    Mock.state.bank = { [tab] = contents }
    Mock.asBlizzard(function()
        panel.__buttons = {}
        for slot = 1, 28 do
            local button = Mock.blizzardFrame("ItemButton", nil, panel)
            button.__tab, button.__slot, button.__level = tab, slot, 6
            panel.__buttons[#panel.__buttons + 1] = button
        end
        panel:Show()
    end)
    Mock.fire("BANKFRAME_OPENED")
end

-- the bank shows another tab: no event, just a click
function Mock.bankTab(tab, contents)
    local panel = _G.BankPanel
    Mock.state.bank = { [tab] = contents }
    Mock.asBlizzard(function()
        for _, button in ipairs(panel.__buttons) do
            button.__tab = tab
        end
    end)
    Mock.fire("GLOBAL_MOUSE_UP", "LeftButton")
    Mock.advance(0)
end

function Mock.openCharacter()
    Mock.asBlizzard(function()
        _G.PaperDollFrame:Show()
    end)
end

function Mock.closeCharacter()
    Mock.asBlizzard(function()
        _G.PaperDollFrame:Hide()
    end)
end

-- the file id the mock client gives for a file name (stable, made from the name)
function Mock.fileID(name)
    local sum = 0
    for index = 1, #name do
        sum = (sum * 31 + name:byte(index)) % 900000
    end
    return 1000000 + sum
end

-- the world map opened on / moved to a map
function Mock.showMap(mapID)
    local map = _G.WorldMapFrame
    local opening = not map.__shown
    Mock.asBlizzard(function()
        map.__mapID = mapID
        if opening then
            map:Show()
        end
    end)
    for _, event in ipairs(opening and { "MapCanvas.MapSet", "WorldMapOnShow" } or { "MapCanvas.MapSet" }) do
        for _, callback in ipairs(Mock.callbacks[event] or {}) do
            callback.fn(callback.owner, mapID)
        end
    end
end

-- the mouse over an item: the tooltip Blizzard fills, then the addons' post-calls. Returns the lines the
-- addon added. lines: what the tooltip data carries (nil: the item's own, as Mock.lines makes them)
function Mock.hover(item, data)
    local tooltip = newWidget("GameTooltip", nil, UIParent)
    tooltip.__tipLines = {}
    if data == nil then
        local info = Mock.state.items[item]
        data = { id = item, type = 0, lines = info and Mock.lines(info) or { { leftText = "An item" }, { leftText = "Binds when picked up" } } }
    end
    for _, call in ipairs(Mock.postCalls) do
        if call.kind == 0 then
            call.fn(tooltip, data)
        end
    end
    local out = {}
    for _, line in ipairs(tooltip.__tipLines) do
        out[#out + 1] = line
    end
    return out
end

-- the mouse drags a frame and drops it with its middle at (x, y); shift: whether Shift is held.
-- Returns whether the frame let itself be moved.
function Mock.drag(frame, x, y, shift)
    Mock.state.shift = shift == true
    if frame.__dragButton and frame.__scripts.OnDragStart then
        frame.__scripts.OnDragStart(frame, "LeftButton")
    end
    local moved = frame.__moving == true
    if moved then
        frame.__center = { x, y } -- (the client re-anchors a moved frame where it was dropped)
    end
    if frame.__dragButton and frame.__scripts.OnDragStop then
        frame.__scripts.OnDragStop(frame)
    end
    frame.__center = nil
    Mock.state.shift = false
    return moved
end

function Mock.slash(text)
    SlashCmdList.AKFOREVERBIOMES(text or "")
end

------------------------------------------------------------------------
-- Reading what the addon drew
------------------------------------------------------------------------
function Mock.plain(text)
    return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- the banner: the names on screen ("Forest, Snowy"; "" when it shows no name), or nil
-- when the line itself is not on screen. second: read the second banner instead.
function Mock.bannerLine(second)
    local label = second and _G.AKForeverBiomesSecondBanner or not second and _G.AKForeverBiomesBanner
    if not label or not label:IsVisible() then
        return nil
    end
    local words = {}
    for _, name in ipairs(label.names) do
        if name:IsVisible() then
            words[#words + 1] = Mock.plain(name:GetText())
        end
    end
    return table.concat(words, ", ")
end

-- the banner's art on screen: how many diamonds, hairlines and plate pieces
function Mock.bannerArt(second)
    local label = second and _G.AKForeverBiomesSecondBanner or not second and _G.AKForeverBiomesBanner
    local art = { diamonds = 0, pieces = 0, fading = 0 }
    if not label or not label:IsVisible() then
        return art
    end
    for _, diamond in ipairs(label.diamonds) do
        if diamond:IsVisible() then
            art.diamonds = art.diamonds + 1
        end
    end
    for _, piece in ipairs(label.banner) do
        if piece:IsVisible() then
            art.pieces = art.pieces + 1
            if piece.__gradient then
                art.fading = art.fading + 1
            end
        end
    end
    return art
end

-- the world map made full-screen (true) or small again (false), as its corner button does
function Mock.sizeMap(maximized)
    local map = _G.WorldMapFrame
    Mock.asBlizzard(function() map.__maximized = maximized end)
    for _, callback in ipairs(Mock.callbacks[maximized and "WorldMapMaximized" or "WorldMapMinimized"] or {}) do
        callback.fn(callback.owner)
    end
end

-- the label on the world map: its words, or nil when nothing is to be seen
function Mock.mapLine()
    local label = _G.AKForeverBiomesMapLabel
    if not label or not label:IsVisible() or label:GetAlpha() == 0 then
        return nil
    end
    return Mock.plain(label.text:GetText())
end

-- our own tooltip's lines, plain
function Mock.tip()
    local tip = _G.AKForeverBiomesTip
    local out = {}
    for _, line in ipairs(tip and tip.__tipLines or {}) do
        out[#out + 1] = Mock.plain(line.text)
    end
    return out
end

local function buttonWord(kind, button)
    if kind == "bags" then
        return button.__bag .. ":" .. button.__id
    elseif kind == "bank" then
        return "tab " .. button.__tab .. ":" .. button.__slot
    end
    return button.__name
end

-- our textures drawn on a button and on screen; glow: only the additive ones (the glow), or only the others
local function texturesOn(button, glow)
    local out = {}
    for _, frame in ipairs(Mock.frames) do
        if frame.__kind == "Texture" and frame.__shown and frame.__points[1] and frame.__points[1][2] == button
            and (frame.__blend == "ADD") == glow and frame:IsVisible() then
            out[#out + 1] = frame
        end
    end
    return out
end

-- the bag slots / bank slots / character slots wearing a border, as sorted words ("0:3", "tab 6:2",
-- "CharacterTrinket0Slot") - only borders that are on screen
function Mock.borders(kind)
    local out = {}
    for _, button in ipairs(Mock.ns.Marks.Shown(kind)) do
        if #texturesOn(button, false) > 0 then
            out[#out + 1] = buttonWord(kind, button)
        end
    end
    table.sort(out)
    return table.concat(out, " ")
end

-- the slots wearing a glow that is on screen, as the same words; and per slot the list of its lights
function Mock.glows(kind)
    local out, textures = {}, {}
    for _, button in ipairs(Mock.ns.Marks.Shown(kind)) do
        local found = texturesOn(button, true)
        if #found > 0 then
            out[#out + 1] = buttonWord(kind, button)
            textures[#textures + 1] = found
        end
    end
    table.sort(out)
    return table.concat(out, " "), textures
end

-- every glow texture on screen over one of Blizzard's buttons, bordered or not
function Mock.glowCount()
    local count = 0
    for _, frame in ipairs(Mock.frames) do
        local on = frame.__points[1] and frame.__points[1][2]
        if frame.__kind == "Texture" and frame.__blend == "ADD" and frame.__shown and type(on) == "table"
            and on.__blizzard and frame:IsVisible() then
            count = count + 1
        end
    end
    return count
end

return Mock

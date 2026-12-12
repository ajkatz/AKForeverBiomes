-- Display: the biome line under the minimap (where you stand) and the label on the world map (the zone
-- you look at).
--
-- Both are frames of our own. The minimap line is a child of the Minimap itself (as every minimap button
-- addon's frames are) - NOT of MinimapCluster, which sizes itself from its children. The map label is a
-- child of WorldMapFrame, drawn in the strata Blizzard's own map buttons use. Nothing of Blizzard's is
-- moved, resized, hidden or scripted; the map's changes are heard through EventRegistry.
local _, ns = ...

local Display = {}
ns.Display = Display

local NO_BIOME = "|cff9d9d9dNo biome|r"
local DULL = "|cff9d9d9d"

Display.stats = { minimap = 0, map = 0 }

------------------------------------------------------------------------
-- A tooltip of our own (Blizzard's GameTooltip is never owned or cleared by addon code in this family)
------------------------------------------------------------------------
local tip

local function ourTip()
    if not tip then
        tip = CreateFrame("GameTooltip", "AKForeverBiomesTip", UIParent, "GameTooltipTemplate")
    end
    return tip
end

local function showTip(owner)
    local t = ourTip()
    local here = ns.Where.here
    t:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
    t:AddLine(here.sub and here.zone and (here.sub .. ", " .. here.zone) or here.zone or here.sub or "Biome")
    local biomes = ns.Where.Ordered(here.biomes)
    if #biomes == 0 then
        t:AddLine("No biome here: no biome bonus counts.", 0.62, 0.62, 0.62)
    end
    for _, biome in ipairs(biomes) do
        local c = ns.Where.COLORS[biome.key] or { 1, 1, 1 }
        t:AddLine(biome.name, c[1], c[2], c[3])
    end
    local carried = ns.Gear:Carried()
    local shown = false
    for _, group in ipairs({ { carried.worn, "worn" }, { carried.bags, "in your bags" } }) do
        for _, entry in ipairs(group[1]) do
            if entry.active then
                if not shown then
                    t:AddLine(" ")
                    t:AddLine("Boosted here", 0.25, 1, 0.5)
                    shown = true
                end
                t:AddLine(ns.Gear.Name(entry.item) .. "  " .. DULL .. group[2] .. "|r", 1, 1, 1)
            end
        end
    end
    -- (gear whose bonus does not count here is not listed: the hover says what this place gives you)
    t:Show()
end

------------------------------------------------------------------------
-- The line under the minimap
--
-- The biomes' short names, each in its own colour, a gold diamond between two, on a dark plate that
-- fades out to the sides between two gold hairlines (the look of the game's own zone banners).
-- Everything is drawn with plain textures of the label's own: no art file ships with the addon.
------------------------------------------------------------------------
local label

local GOLD = { 0.86, 0.71, 0.36 }
local GREY = { 0.62, 0.62, 0.62 }
local WHITE = { 1, 1, 1 }
local BANNER_HEIGHT = 18
local PLATE = 0.62      -- how dark the banner's plate is
local FADE = 22         -- how far the plate takes to fade out, each side
local PAD = 6           -- plate past the words, before it fades
local GAP = 5           -- between a name and a diamond
local DIAMOND = 5

-- '/biome motion off' stills every moving part
local function moving()
    return ns:GetOption("motion") ~= false
end

local function coordsShown()
    return ns.First(GetCVar, "minimapShowPlayerCoords") == "1"
end

-- a texture of one colour whose alpha runs from one value to another, left to right
local function fading(texture, color, from, to)
    texture:SetColorTexture(1, 1, 1, 1)
    texture:SetGradient("HORIZONTAL", CreateColor(color[1], color[2], color[3], from), CreateColor(color[1], color[2], color[3], to))
end

local BLACK = { 0, 0, 0 }

-- the banner's art: the plate (a solid middle and two fading ends) and the two hairlines (two halves
-- each, fading outwards). A client that cannot fade gets a plain plate and plain lines, edge to edge.
local function buildBanner(frame)
    local art = {}
    local canFade = type(CreateColor) == "function"
    local plate = frame:CreateTexture(nil, "BACKGROUND")
    plate:SetColorTexture(0, 0, 0, PLATE)
    art[#art + 1] = plate
    if canFade then
        plate:SetPoint("TOPLEFT", frame, "TOPLEFT", FADE, 0)
        plate:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -FADE, 0)
        local left = frame:CreateTexture(nil, "BACKGROUND")
        left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        left:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", FADE, 0)
        fading(left, BLACK, 0, PLATE)
        local right = frame:CreateTexture(nil, "BACKGROUND")
        right:SetPoint("TOPLEFT", frame, "TOPRIGHT", -FADE, 0)
        right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        fading(right, BLACK, PLATE, 0)
        art[#art + 1], art[#art + 2] = left, right
    else
        plate:SetAllPoints(frame)
    end
    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        if canFade then
            local left = frame:CreateTexture(nil, "BORDER")
            left:SetHeight(1)
            left:SetPoint(edge .. "LEFT", frame, edge .. "LEFT", 0, 0)
            left:SetPoint(edge .. "RIGHT", frame, edge, 0, 0)
            fading(left, GOLD, 0, 0.9)
            local right = frame:CreateTexture(nil, "BORDER")
            right:SetHeight(1)
            right:SetPoint(edge .. "LEFT", frame, edge, 0, 0)
            right:SetPoint(edge .. "RIGHT", frame, edge .. "RIGHT", 0, 0)
            fading(right, GOLD, 0.9, 0)
            art[#art + 1], art[#art + 2] = left, right
        else
            local line = frame:CreateTexture(nil, "BORDER")
            line:SetHeight(1)
            line:SetPoint(edge .. "LEFT", frame, edge .. "LEFT", 0, 0)
            line:SetPoint(edge .. "RIGHT", frame, edge .. "RIGHT", 0, 0)
            line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55)
            art[#art + 1] = line
        end
    end
    return art
end

local function ensureLabel()
    if label then
        return label
    end
    local minimap = _G.Minimap
    if type(minimap) ~= "table" or type(minimap.GetObjectType) ~= "function" then
        return nil
    end
    label = CreateFrame("Frame", "AKForeverBiomesMinimapLabel", minimap)
    label:SetSize(60, BANNER_HEIGHT)
    label.names, label.diamonds = {}, {}
    label.banner = buildBanner(label)
    -- the line fades in when the biomes change: an animation of the label's own (no timer of ours)
    if type(label.CreateAnimationGroup) == "function" then
        local group = label:CreateAnimationGroup()
        local alpha = group:CreateAnimation("Alpha")
        alpha:SetFromAlpha(0.1)
        alpha:SetToAlpha(1)
        alpha:SetDuration(0.5)
        alpha:SetSmoothing("OUT")
        label.fadeIn = group
    end
    label:EnableMouse(true)
    label:SetScript("OnEnter", function(self)
        ns.SafeCall(showTip, self)
    end)
    label:SetScript("OnLeave", function()
        if tip then
            tip:Hide()
        end
    end)
    return label
end

local function nameAt(frame, index)
    local name = frame.names[index]
    if not name then
        name = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        frame.names[index] = name
    end
    return name
end

local function diamondAt(frame, index)
    local diamond = frame.diamonds[index]
    if not diamond then
        diamond = frame:CreateTexture(nil, "ARTWORK")
        diamond:SetSize(DIAMOND, DIAMOND)
        diamond:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)
        diamond:SetRotation(math.pi / 4) -- a square on its corner
        frame.diamonds[index] = diamond
    end
    return diamond
end

-- the banner's words: a name per biome (or the grey "No biome"), diamonds between. Returns the label's width.
local function layBanner(frame, biomes)
    local count = math.max(1, #biomes)
    local widths, total = {}, (count - 1) * (DIAMOND + 2 * GAP)
    for index = 1, count do
        local biome = biomes[index]
        local color = biome and (ns.Where.COLORS[biome.key] or WHITE) or GREY
        local name = nameAt(frame, index)
        name:SetText(biome and biome.short or "No biome")
        name:SetTextColor(color[1], color[2], color[3])
        widths[index] = name:GetStringWidth() or 0
        total = total + widths[index]
    end
    local x = -total / 2
    for index = 1, count do
        local name = frame.names[index]
        name:ClearAllPoints()
        name:SetPoint("LEFT", frame, "CENTER", math.floor(x + 0.5), 0)
        name:Show()
        x = x + widths[index]
        if index < count then
            local diamond = diamondAt(frame, index)
            diamond:ClearAllPoints()
            diamond:SetPoint("CENTER", frame, "CENTER", math.floor(x + GAP + DIAMOND / 2 + 0.5), 0)
            diamond:Show()
            x = x + DIAMOND + 2 * GAP
        end
    end
    for index = count + 1, #frame.names do
        frame.names[index]:Hide()
    end
    for index = count, #frame.diamonds do
        frame.diamonds[index]:Hide()
    end
    return total + 2 * (PAD + FADE)
end

function Display:ApplyMinimap()
    if not ns:GetOption("minimap") then
        if label then
            label:Hide()
        end
        return
    end
    local frame = ensureLabel()
    if not frame then
        return
    end
    local here = ns.Where.here
    local biomes = ns.Where.Ordered(here.biomes)
    frame:SetSize(layBanner(frame, biomes), BANNER_HEIGHT)
    frame:ClearAllPoints()
    -- under the minimap; a row lower when the game's own coordinates line is there
    frame:SetPoint("TOP", _G.Minimap, "BOTTOM", 0, coordsShown() and -22 or -6)
    frame:Show()
    local words = #biomes > 0 and ns.Where.Text(here.biomes, true, true) or "No biome"
    if moving() and frame.fadeIn and self.minimapText and self.minimapText ~= words then
        frame.fadeIn:Stop()
        frame.fadeIn:Play()
    end
    self.minimapText = words
    self.stats.minimap = self.stats.minimap + 1
end

------------------------------------------------------------------------
-- The label on the world map
------------------------------------------------------------------------
local mapLabel

local function ensureMapLabel()
    if mapLabel then
        return mapLabel
    end
    local map = _G.WorldMapFrame
    if type(map) ~= "table" or type(map.GetObjectType) ~= "function" then
        return nil
    end
    mapLabel = CreateFrame("Frame", "AKForeverBiomesMapLabel", map)
    mapLabel:SetFrameStrata("HIGH") -- where Blizzard's own buttons on the map are drawn
    mapLabel:SetSize(200, 18)
    local anchor = type(map.ScrollContainer) == "table" and map.ScrollContainer or map
    mapLabel:SetPoint("TOP", anchor, "TOP", 0, -8)
    mapLabel.plate = mapLabel:CreateTexture(nil, "BACKGROUND")
    mapLabel.plate:SetAllPoints(mapLabel)
    mapLabel.plate:SetColorTexture(0, 0, 0, 0.6)
    mapLabel.text = mapLabel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mapLabel.text:SetPoint("TOP", mapLabel, "TOP", 0, -4)
    mapLabel.text:SetJustifyH("CENTER")
    mapLabel:SetScript("OnShow", function()
        ns.SafeCall(Display.ApplyMap, Display)
    end)
    return mapLabel
end

-- the words for a map: "Winterspring: Forest and Grassland, Snowy, Mountainous" and a line per place
-- inside that adds a biome ("Everlook: Strongholds and Cities"); nil when the map is no biome's
function Display.MapWords(mapID)
    local found = ns.Where:OfMap(mapID)
    if not found then
        return nil
    end
    local lines = {}
    if next(found.biomes) then
        lines[1] = found.name .. ": " .. ns.Where.Text(found.biomes)
    elseif #found.parts > 0 then
        lines[1] = found.name .. ": " .. NO_BIOME
    else
        return nil
    end
    for _, part in ipairs(found.parts) do
        lines[#lines + 1] = DULL .. part.name .. ":|r " .. ns.Where.Text(part.biomes)
    end
    return table.concat(lines, "\n"), #lines
end

function Display:ApplyMap()
    local map = _G.WorldMapFrame
    if type(map) ~= "table" then
        return
    end
    if not ns:GetOption("map") then
        if mapLabel then
            mapLabel:Hide()
        end
        return
    end
    local shown = ns.First(map.IsShown, map)
    if shown ~= true then
        return -- nothing is drawn for a closed map; the label is made when the map is first seen
    end
    local frame = ensureMapLabel()
    if not frame then
        return
    end
    local mapID = ns.ReadableNumber(ns.First(map.GetMapID, map))
    local words, count = nil, 0
    if mapID then
        words, count = Display.MapWords(mapID)
    end
    self.mapText, self.mapID = words, mapID
    if not words then
        frame.text:SetText("")
        frame:SetAlpha(0) -- (kept shown, so that its OnShow keeps following the map window)
        return
    end
    frame.text:SetText(words)
    frame:SetSize(math.max(120, (frame.text:GetStringWidth() or 0) + 16), 8 + 14 * count)
    frame:SetAlpha(1)
    frame:Show()
    self.stats.map = self.stats.map + 1
end

------------------------------------------------------------------------
-- Wiring
------------------------------------------------------------------------
local function applyMinimap()
    Display:ApplyMinimap()
end

local function applyMap()
    ns.SafeCall(Display.ApplyMap, Display)
end

local registered = false
local function listenToMap()
    if registered or type(EventRegistry) ~= "table" or type(EventRegistry.RegisterCallback) ~= "function" then
        return
    end
    registered = true
    EventRegistry:RegisterCallback("MapCanvas.MapSet", applyMap, Display)
    EventRegistry:RegisterCallback("WorldMapOnShow", applyMap, Display)
end
Display.listening = function()
    return registered
end

ns:Listen("LOGIN", function()
    applyMinimap()
    listenToMap()
    applyMap()
end)
ns:Listen("BIOME_CHANGED", applyMinimap)
ns:Listen("OPTION_CHANGED", function(key)
    if key == "minimap" then
        applyMinimap()
    elseif key == "map" then
        applyMap()
    end
end)
ns:On("CVAR_UPDATE", function(_, name)
    if ns.ReadableString(name) == "minimapShowPlayerCoords" then
        applyMinimap()
    end
end)

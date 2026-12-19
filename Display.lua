-- Display: the biome banner under the minimap (where you stand) and the label on the world map (the zone
-- you look at).
--
-- Both are frames of our own. The banner is a child of UIParent, anchored under the Minimap itself (NOT
-- under MinimapCluster, which sizes itself from its children) until it is Shift-dragged somewhere else
-- (the place is saved). The map label is a child of WorldMapFrame, drawn in the strata Blizzard's own
-- map buttons use. Nothing of Blizzard's is moved, resized, hidden or scripted; the map's changes are
-- heard through EventRegistry.
local _, ns = ...

local Display = {}
ns.Display = Display

local NO_BIOME = "|cff9d9d9dNo biome|r"
local DULL = "|cff9d9d9d"

Display.stats = { banner = 0, map = 0 }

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

-- the middle of a frame on the screen (x, y), or nil when the client does not say
local function middleOf(frame)
    if type(frame) ~= "table" or type(frame.GetCenter) ~= "function" then
        return nil
    end
    local ok, x, y = pcall(frame.GetCenter, frame)
    if not ok then
        return nil
    end
    return ns.ReadableNumber(x), ns.ReadableNumber(y)
end

local function showTip(owner)
    local t = ourTip()
    local here = ns.Where.here
    -- under the banner, to its left (the minimap's side of the screen), while it sits in the upper half of
    -- the screen; above it in the lower half
    local _, middle = middleOf(owner)
    local height = ns.ReadableNumber(ns.First(UIParent.GetHeight, UIParent))
    t:SetOwner(owner, (middle and height and middle < height / 2) and "ANCHOR_TOP" or "ANCHOR_BOTTOMLEFT")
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
    if owner.canMove then
        t:AddLine(" ")
        t:AddLine("Shift-drag to move", 0.62, 0.62, 0.62)
    end
    t:Show()
end

------------------------------------------------------------------------
-- The banner
--
-- The biomes' short names, each in its own colour, a gold diamond between two, on a faint plate that
-- fades out to the sides between two gold hairlines (the look of the game's own zone banners).
-- Everything is drawn with plain textures of the label's own: no art file ships with the addon.
------------------------------------------------------------------------
local label

local GOLD = { 0.86, 0.71, 0.36 }
local GREY = { 0.62, 0.62, 0.62 }
local WHITE = { 1, 1, 1 }
local BANNER_HEIGHT = 18
local PLATE = 0.2       -- how dark the banner's plate is: a tint behind the words, not a shadow
local LINE = 0.6        -- how strong the two hairlines are at their middle
local FADE = 22         -- how far the plate takes to fade out, each side
local PAD = 6           -- plate past the words, before it fades
local GAP = 5           -- between a name and a diamond
local DIAMOND = 5
local UNDER = 6         -- between the minimap's bottom edge and the banner, until it is moved
local UNDER_COORDS = 22 -- the same when the game's own coordinates line is shown there: a row lower
local LEVEL = 60        -- drawn above the bars of its own layer: a banner dragged onto an action bar or an
                        -- XP bar must stay in sight, or it could not be dragged away again

-- '/biome motion off' stills every moving part
local function moving()
    return ns:GetOption("motion") ~= false
end

local function coordsShown()
    return ns.First(GetCVar, "minimapShowPlayerCoords") == "1"
end

-- where the banner sits: the saved place (its bottom middle, counted from the screen's bottom middle),
-- or under the minimap ('under': how far under its bottom edge)
function Display.Place()
    local place = ns.db and ns.db.place
    if type(place) == "table" and type(place.x) == "number" and type(place.y) == "number" then
        return { x = place.x, y = place.y, moved = true, level = LEVEL }
    end
    return { under = coordsShown() and UNDER_COORDS or UNDER, moved = false, level = LEVEL }
end

-- the banner was dropped somewhere: keep that place for the next session
local function savePlace(frame)
    local x = middleOf(frame)
    local screenX = middleOf(UIParent)
    local bottom = ns.ReadableNumber(ns.First(frame.GetBottom, frame))
    if not (x and screenX and bottom) then
        return false
    end
    ns.db.place = { x = math.floor(x - screenX + 0.5), y = math.floor(bottom + 0.5) }
    return true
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
            fading(left, GOLD, 0, LINE)
            local right = frame:CreateTexture(nil, "BORDER")
            right:SetHeight(1)
            right:SetPoint(edge .. "LEFT", frame, edge, 0, 0)
            right:SetPoint(edge .. "RIGHT", frame, edge .. "RIGHT", 0, 0)
            fading(right, GOLD, LINE, 0)
            art[#art + 1], art[#art + 2] = left, right
        else
            local line = frame:CreateTexture(nil, "BORDER")
            line:SetHeight(1)
            line:SetPoint(edge .. "LEFT", frame, edge .. "LEFT", 0, 0)
            line:SetPoint(edge .. "RIGHT", frame, edge .. "RIGHT", 0, 0)
            line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], LINE * 0.6)
            art[#art + 1] = line
        end
    end
    return art
end

local function ensureLabel()
    if label then
        return label
    end
    if type(UIParent) ~= "table" or type(UIParent.GetObjectType) ~= "function" then
        return nil
    end
    label = CreateFrame("Frame", "AKForeverBiomesBanner", UIParent)
    label:SetSize(60, BANNER_HEIGHT)
    label:SetFrameStrata("MEDIUM")
    label:SetFrameLevel(LEVEL)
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
    -- Shift-drag moves the banner; where it is dropped is saved. A frame of our own that nothing of
    -- Blizzard's is anchored to: moving it is allowed in combat too.
    if type(label.SetMovable) == "function" and type(label.RegisterForDrag) == "function"
        and type(label.StartMoving) == "function" and type(label.StopMovingOrSizing) == "function" then
        label:SetMovable(true)
        if type(label.SetClampedToScreen) == "function" then
            label:SetClampedToScreen(true)
        end
        label:RegisterForDrag("LeftButton")
        label.canMove = true
        label:SetScript("OnDragStart", function(self)
            if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() == true then
                self.dragging = true
                self:StartMoving()
            end
        end)
        label:SetScript("OnDragStop", function(self)
            if not self.dragging then
                return
            end
            self:StopMovingOrSizing()
            self.dragging = false
            ns.SafeCall(savePlace, self)
            ns.SafeCall(Display.ApplyBanner, Display)
        end)
    end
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

function Display:ApplyBanner()
    if not ns:GetOption("minimap") then
        if label then
            label:Hide()
        end
        return
    end
    local place = Display.Place()
    local minimap = _G.Minimap
    local hasMinimap = type(minimap) == "table" and type(minimap.GetObjectType) == "function"
    if not place.moved and not hasMinimap then
        if label then
            label:Hide() -- (a client without the minimap: there is nothing to sit under)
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
    if not frame.dragging then -- (a banner in the hand is left where the mouse has it)
        frame:ClearAllPoints()
        if place.moved then
            frame:SetPoint("BOTTOM", UIParent, "BOTTOM", place.x, place.y)
        else
            frame:SetPoint("TOP", minimap, "BOTTOM", 0, -place.under)
        end
    end
    frame:Show()
    local words = #biomes > 0 and ns.Where.Text(here.biomes, true, true) or "No biome"
    if moving() and frame.fadeIn and self.bannerText and self.bannerText ~= words then
        frame.fadeIn:Stop()
        frame.fadeIn:Play()
    end
    self.bannerText = words
    self.stats.banner = self.stats.banner + 1
end

------------------------------------------------------------------------
-- The label on the world map. The top middle of the map is where the game writes the name of the
-- area under the mouse, and the bottom corners hold its coordinates and buttons, so:
--   full-screen map: inside the map, at its bottom middle - wide enough to clear both corners;
--   small map window: under the window, off the map - there the bottom middle is too narrow, and the
--   label ran into the game's "Player:" coordinates.
------------------------------------------------------------------------
local mapLabel

local MAP_GAP = 8       -- full-screen: between the map's bottom edge and the label, inside the map
local MAP_UNDER = 10    -- small window: between the map's bottom edge and the label under it, which
                        -- clears the window's border
local MAP_PLATE = 0.3   -- how dark the plate behind the words is: a tint, the map shows through

-- which place the label takes. Only a map that SAYS it is small gets the label under it: under a
-- full-screen map it would be off the screen, so a client that does not answer keeps it inside.
local function mapPlaceOf(map)
    return ns.First(map.IsMaximized, map) == false and "under" or "inside"
end

local function placeMapLabel(frame, map)
    local place = mapPlaceOf(map)
    if frame.place == place then
        return
    end
    frame.place = place
    local anchor = type(map.ScrollContainer) == "table" and map.ScrollContainer or map
    frame:ClearAllPoints()
    if place == "under" then
        frame:SetPoint("TOP", anchor, "BOTTOM", 0, -MAP_UNDER)
    else
        frame:SetPoint("BOTTOM", anchor, "BOTTOM", 0, MAP_GAP)
    end
end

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
    mapLabel.plate = mapLabel:CreateTexture(nil, "BACKGROUND")
    mapLabel.plate:SetAllPoints(mapLabel)
    mapLabel.plate:SetColorTexture(0, 0, 0, MAP_PLATE)
    mapLabel.text = mapLabel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mapLabel.text:SetPoint("BOTTOM", mapLabel, "BOTTOM", 0, 4)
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
    placeMapLabel(frame, map)
    self.mapPlace = frame.place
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
local function applyBanner()
    Display:ApplyBanner()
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
    EventRegistry:RegisterCallback("WorldMapMinimized", applyMap, Display)
    EventRegistry:RegisterCallback("WorldMapMaximized", applyMap, Display)
end
Display.listening = function()
    return registered
end

ns:Listen("LOGIN", function()
    applyBanner()
    listenToMap()
    applyMap()
end)
ns:Listen("BIOME_CHANGED", applyBanner)
ns:Listen("OPTION_CHANGED", function(key)
    if key == "minimap" then
        applyBanner()
    elseif key == "map" then
        applyMap()
    end
end)

ns:On("CVAR_UPDATE", function(_, name)
    if ns.ReadableString(name) == "minimapShowPlayerCoords" then
        applyBanner()
    end
end)

-- '/biome place reset' puts a moved banner back under the minimap
ns:RegisterCommand("place", "reset: the banner back under the minimap (Shift-drag moves it)", function(rest)
    if string.lower(rest or "") == "reset" then
        ns.db.place = nil
        applyBanner()
        ns:Print("The banner is back under the minimap.")
        return
    end
    ns:Print("Hold Shift and drag the banner to move it. '/biome place reset' puts it back under the minimap.")
end)

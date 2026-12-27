-- Display: the biome banner under the minimap (where you stand) and the label on the world map (the zone
-- you look at).
--
-- Both are frames of our own. The banner is a child of UIParent, anchored under the Minimap itself (NOT
-- under MinimapCluster, which sizes itself from its children) until it is Shift-dragged somewhere else
-- (the place is saved). The map label is a child of WorldMapFrame, drawn in the strata Blizzard's own
-- map buttons use. Nothing of Blizzard's is moved, resized, hidden or scripted; the map's changes are
-- heard through EventRegistry.
--
-- '/biome second on' adds a SECOND banner: the same words in the same look, with its own switch and its
-- own saved place, to Shift-drag wherever the eyes are in a fight (by the target frame, by the player
-- frame, over the bars) while the first one stays under the minimap.
local _, ns = ...

local Display = {}
ns.Display = Display

local NO_BIOME = "|cff9d9d9dNo biome|r"
local DULL = "|cff9d9d9d"

Display.stats = { banner = 0, second = 0, map = 0 }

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
-- the two banners: the frame's name, the switch that shows it, where its place is saved, its counter,
-- and the two settings of its shape (which way it grows, how many biomes it puts in a row)
local BANNERS = {
    main = { frame = "AKForeverBiomesBanner", option = "minimap", saved = "place", stat = "banner",
        growKey = "grow", rowsKey = "rows", says = "The banner" },
    second = { frame = "AKForeverBiomesSecondBanner", option = "second", saved = "place2", stat = "second",
        growKey = "grow2", rowsKey = "rows2", says = "The second banner" },
}
local labels = {} -- [which] = the banner's frame, once it was made

-- Which way a banner grows when its words get longer: from its middle out to both sides, to the right
-- (its left edge stays put) or to the left (its right edge stays put). More rows always go downwards:
-- the top row stays where it is.
local GROWS = { middle = true, right = true, left = true }
local MOST_IN_ROW = 9   -- '/biome rows 1' .. '/biome rows 9'; 0 = no limit: one row

local GOLD = { 0.86, 0.71, 0.36 }
local GREY = { 0.62, 0.62, 0.62 }
local WHITE = { 1, 1, 1 }
local BANNER_HEIGHT = 18
local ROW_STEP = 14     -- from one row of names to the next, in a banner of several rows
local PLATE = 0.2      -- how dark the banner's plate is: a tint behind the words, not a shadow
local LINE = 0.6        -- how strong the two hairlines are at their middle
local FADE = 22         -- how far the plate takes to fade out, each side
local PAD = 6           -- plate past the words, before it fades
local GAP = 5           -- between a name and a diamond
local DIAMOND = 5
local UNDER = 6         -- between the minimap's bottom edge and the banner, until it is moved
local UNDER_COORDS = 22 -- the same when the game's own coordinates line is shown there: a row lower
local LEVEL = 60        -- drawn above the bars of its own layer: a banner dragged onto an action bar or an
                        -- XP bar must stay in sight, or it could not be dragged away again
local UNDER_TARGET = 4  -- the second banner, until it is moved: this far under the target frame
local DROP = 140        -- ... or, on a screen without that frame, this far under the screen's top edge

-- a frame of the game's by its global name, or nil
local function gameFrame(name)
    local frame = _G[name]
    if type(frame) == "table" and type(frame.GetObjectType) == "function" then
        return frame
    end
    return nil
end

-- '/biome motion off' stills every moving part
local function moving()
    return ns:GetOption("motion") ~= false
end

local function coordsShown()
    return ns.First(GetCVar, "minimapShowPlayerCoords") == "1"
end

-- where a banner sits ('main', the default, or 'second'): the saved place (its bottom middle, counted
-- from the screen's bottom middle), or its home until it is moved - 'under': how far under the bottom
-- edge of the minimap (the first banner) or of the target frame (the second); 'drop': how far under
-- the top of the screen (the second, where the target frame has no place on the screen)
--
-- A saved place is the point that stays put: x = the banner's middle, or the edge it grows away from
-- ('grow' says which the place was saved for); y = the bottom of its top row.
function Display.Place(which)
    local spec = BANNERS[which] or BANNERS.main
    local place = ns.db and ns.db[spec.saved]
    if type(place) == "table" and type(place.x) == "number" and type(place.y) == "number" then
        return { x = place.x, y = place.y, moved = true, level = LEVEL, grow = GROWS[place.grow] and place.grow or "middle" }
    end
    if spec == BANNERS.second then
        local target = gameFrame("TargetFrame")
        if target and middleOf(target) then
            return { under = UNDER_TARGET, moved = false, level = LEVEL, home = "target" }
        end
        return { drop = DROP, moved = false, level = LEVEL, home = "screen" }
    end
    return { under = coordsShown() and UNDER_COORDS or UNDER, moved = false, level = LEVEL, home = "minimap" }
end

-- a banner's shape: which way it grows, the most biomes it puts in one row (0: no limit, one row), and
-- how many rows it has on screen now. A setting that is no setting (a file edited by hand) is the default.
function Display.Shape(which)
    which = BANNERS[which] and which or "main"
    local spec = BANNERS[which]
    local grow, rows = ns:GetOption(spec.growKey), ns:GetOption(spec.rowsKey)
    if not GROWS[grow] then
        grow = "middle"
    end
    if type(rows) ~= "number" or rows < 1 or rows > MOST_IN_ROW or rows % 1 ~= 0 then
        rows = 0
    end
    local frame = labels[which]
    return { grow = grow, rows = rows, drawn = frame and frame.rows or 0 }
end

-- the side of the banner that stays put, as the anchor's name wants it: "" (the middle), "LEFT", "RIGHT"
local function sideOf(grow)
    return grow == "right" and "LEFT" or grow == "left" and "RIGHT" or ""
end

-- how far the point that stays put is from the banner's middle, for a banner this wide
local function fromMiddle(grow, width)
    return grow == "right" and -width / 2 or grow == "left" and width / 2 or 0
end

-- a banner was dropped somewhere: keep that place for the next session
local function savePlace(frame)
    local x = middleOf(frame)
    local screenX = middleOf(UIParent)
    local bottom = ns.ReadableNumber(ns.First(frame.GetBottom, frame))
    if not (x and screenX and bottom) then
        return false
    end
    local grow = Display.Shape(frame.which).grow
    local below = (frame.tall or BANNER_HEIGHT) - BANNER_HEIGHT -- the rows under the top one
    ns.db[BANNERS[frame.which].saved] = {
        x = math.floor(x - screenX + fromMiddle(grow, frame.wide or 0) + 0.5),
        y = math.floor(bottom + below + 0.5),
        grow = grow ~= "middle" and grow or nil,
    }
    return true
end

-- A place saved for another way of growing is counted over once, with the banner as wide as it is now:
-- switching between middle, right and left leaves the banner where it is, and only what it does next
-- changes.
local function settle(spec, place, grow, width)
    if place.grow == grow then
        return place
    end
    local middle = place.x - fromMiddle(place.grow, width)
    place.x, place.grow = math.floor(middle + fromMiddle(grow, width) + 0.5), grow
    ns.db[spec.saved] = { x = place.x, y = place.y, grow = grow ~= "middle" and grow or nil }
    return place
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

local function ensureLabel(which)
    if labels[which] then
        return labels[which]
    end
    if type(UIParent) ~= "table" or type(UIParent.GetObjectType) ~= "function" then
        return nil
    end
    local label = CreateFrame("Frame", BANNERS[which].frame, UIParent)
    label.which = which
    labels[which] = label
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
            ns.SafeCall(Display.ApplyBanner, Display, self.which)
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

-- the banner's words: a name per biome (or the grey "No biome"), a diamond between two names of a row.
-- perRow: the most names in one row (0: all in one row); a row that is full is followed by another
-- under it. grow: rows are centred ('middle'), or start at the left edge ('right') or end at the right
-- edge ('left') - the side that stays put. Returns the label's width, its height and its rows.
local function layBanner(frame, biomes, grow, perRow)
    local count = math.max(1, #biomes)
    if perRow < 1 then
        perRow = count
    end
    local rows = math.ceil(count / perRow)
    local widths, rowWidths, widest = {}, {}, 0
    for index = 1, count do
        local biome = biomes[index]
        local color = biome and (ns.Where.COLORS[biome.key] or WHITE) or GREY
        local name = nameAt(frame, index)
        name:SetText(biome and biome.short or "No biome")
        name:SetTextColor(color[1], color[2], color[3])
        widths[index] = name:GetStringWidth() or 0
        local row = math.floor((index - 1) / perRow) + 1
        rowWidths[row] = (rowWidths[row] and rowWidths[row] + DIAMOND + 2 * GAP or 0) + widths[index]
        widest = math.max(widest, rowWidths[row])
    end
    local height = BANNER_HEIGHT + (rows - 1) * ROW_STEP
    -- names and diamonds are placed from the side of the label that stays put, row by row from the top
    local side = sideOf(grow)
    local from = side == "" and "CENTER" or side
    local x, y, diamonds = 0, 0, 0
    for index = 1, count do
        local row = math.floor((index - 1) / perRow) + 1
        if (index - 1) % perRow == 0 then -- (the first name of a row)
            x = side == "LEFT" and (PAD + FADE) or side == "RIGHT" and -(PAD + FADE) - rowWidths[row] or -rowWidths[row] / 2
            y = (height - BANNER_HEIGHT) / 2 - (row - 1) * ROW_STEP
        end
        local name = frame.names[index]
        name:ClearAllPoints()
        name:SetPoint("LEFT", frame, from, math.floor(x + 0.5), y)
        name:Show()
        x = x + widths[index]
        if index % perRow ~= 0 and index < count then -- (another name follows in this row)
            diamonds = diamonds + 1
            local diamond = diamondAt(frame, diamonds)
            diamond:ClearAllPoints()
            diamond:SetPoint("CENTER", frame, from, math.floor(x + GAP + DIAMOND / 2 + 0.5), y)
            diamond:Show()
            x = x + DIAMOND + 2 * GAP
        end
    end
    for index = count + 1, #frame.names do
        frame.names[index]:Hide()
    end
    for index = diamonds + 1, #frame.diamonds do
        frame.diamonds[index]:Hide()
    end
    return widest + 2 * (PAD + FADE), height, rows
end

-- draws one banner: 'main' (the default) or 'second'
function Display:ApplyBanner(which)
    which = BANNERS[which] and which or "main"
    local spec = BANNERS[which]
    local label = labels[which]
    if not ns:GetOption(spec.option) then
        if label then
            label:Hide()
        end
        return
    end
    local place = Display.Place(which)
    -- what a banner that was never moved hangs under: the minimap, the target frame; nil = the screen
    local home
    if place.home == "minimap" then
        home = gameFrame("Minimap")
        if not home then
            if label then
                label:Hide() -- (a client without the minimap: there is nothing to sit under)
            end
            return
        end
    elseif place.home == "target" then
        home = gameFrame("TargetFrame")
    end
    local frame = ensureLabel(which)
    if not frame then
        return
    end
    local here = ns.Where.here
    local biomes = ns.Where.Ordered(here.biomes)
    local shape = Display.Shape(which)
    local width, height, rows = layBanner(frame, biomes, shape.grow, shape.rows)
    frame:SetSize(width, height)
    frame.wide, frame.tall, frame.rows = width, height, rows
    if not frame.dragging then -- (a banner in the hand is left where the mouse has it)
        -- anchored by the point that stays put: its middle or the edge it grows away from, and its top
        -- row (a banner of several rows reaches further down, not further up)
        local side = sideOf(shape.grow)
        frame:ClearAllPoints()
        if place.moved then
            place = settle(spec, place, shape.grow, width)
            frame:SetPoint("BOTTOM" .. side, UIParent, "BOTTOM", place.x, place.y - (height - BANNER_HEIGHT))
        elseif home then
            frame:SetPoint("TOP" .. side, home, "BOTTOM" .. side, 0, -place.under)
        else
            frame:SetPoint("TOP" .. side, UIParent, "TOP", 0, -place.drop)
        end
    end
    frame:Show()
    local words = #biomes > 0 and ns.Where.Text(here.biomes, true, true) or "No biome"
    if moving() and frame.fadeIn and frame.words and frame.words ~= words then
        frame.fadeIn:Stop()
        frame.fadeIn:Play()
    end
    frame.words = words
    if which == "main" then
        self.bannerText = words
    else
        self.secondText = words
    end
    self.stats[spec.stat] = self.stats[spec.stat] + 1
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
    Display:ApplyBanner("main")
end

local function applySecond()
    ns.SafeCall(Display.ApplyBanner, Display, "second")
end

local function applyBanners()
    applySecond()
    applyBanner()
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
    applyBanners()
    listenToMap()
    applyMap()
end)
ns:Listen("BIOME_CHANGED", applyBanners)
ns:Listen("OPTION_CHANGED", function(key)
    if key == "minimap" then
        applyBanner()
    elseif key == "second" or key == "grow2" or key == "rows2" then
        applySecond()
    elseif key == "grow" or key == "rows" then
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

-- '/biome place reset' puts a moved banner back under the minimap; '/biome place reset second' puts the
-- second banner back where it starts. Neither touches the other's place.
ns:RegisterCommand("place", "reset: the banner back under the minimap | reset second: the second banner back where it starts (Shift-drag moves either)", function(rest)
    local word = string.lower(rest or "")
    if word == "reset" then
        ns.db.place = nil
        applyBanner()
        ns:Print("The banner is back under the minimap.")
        return
    end
    if word == "reset second" then
        ns.db.place2 = nil
        applySecond()
        local home = Display.Place("second").home == "target" and "under the target frame" or "at the top of the screen"
        ns:Print("The second banner is back " .. home .. "."
            .. (ns:GetOption("second") and "" or " '/biome second on' shows it."))
        return
    end
    ns:Print("Hold Shift and drag a banner to move it. '/biome place reset' puts the first back under the minimap, '/biome place reset second' the second back where it starts.")
end)

------------------------------------------------------------------------
-- The shape of a banner: '/biome grow ...' and '/biome rows ...'. Each banner has its own; the word
-- 'second' anywhere in the command means the second banner.
------------------------------------------------------------------------
local GROW_SAYS = {
    middle = "from its middle out to both sides",
    right = "to the right: its left edge stays put",
    left = "to the left: its right edge stays put",
}
local GROW_WORDS = { middle = "middle", center = "middle", centre = "middle", right = "right", left = "left" }

local function rowsSay(rows)
    if rows == 0 then
        return "all its biomes in one row"
    elseif rows == 1 then
        return "one biome to a row, as a list"
    end
    return "at most " .. rows .. " biomes to a row"
end

-- "right second" -> "second", "right"; "2" -> "main", "2"; the word is nil when there is none and false
-- when there are too many
local function bannerAnd(rest)
    local which, word = "main", nil
    for token in string.gmatch(string.lower(rest or ""), "%S+") do
        if token == "second" then
            which = "second"
        elseif word == nil then
            word = token
        else
            word = false
        end
    end
    return which, word
end

ns:RegisterCommand("grow", "middle | right | left: which way a banner grows when its words get longer (add 'second' for the second banner)", function(rest)
    local which, word = bannerAnd(rest)
    local grow = word and GROW_WORDS[word]
    if grow then
        ns:SetOption(BANNERS[which].growKey, grow)
        ns:Print(BANNERS[which].says .. " now grows " .. GROW_SAYS[grow] .. ".")
        return
    end
    for _, each in ipairs({ "main", "second" }) do
        ns:Print(BANNERS[each].says .. " grows " .. GROW_SAYS[Display.Shape(each).grow] .. ".")
    end
    ns:Print("'/biome grow middle', '/biome grow right' or '/biome grow left'; add 'second' for the second banner.")
end)

ns:RegisterCommand("rows", "1 to 9 | off: the most biomes a banner puts in one row - 1 is a list, off is one row (add 'second' for the second banner)", function(rest)
    local which, word = bannerAnd(rest)
    local rows = word and (word == "off" and 0 or tonumber(word))
    if rows and rows % 1 == 0 and rows >= 0 and rows <= MOST_IN_ROW then
        ns:SetOption(BANNERS[which].rowsKey, rows)
        ns:Print(BANNERS[which].says .. " now shows " .. rowsSay(rows) .. ".")
        return
    end
    for _, each in ipairs({ "main", "second" }) do
        ns:Print(BANNERS[each].says .. " shows " .. rowsSay(Display.Shape(each).rows) .. ".")
    end
    ns:Print("'/biome rows 1' to '/biome rows " .. MOST_IN_ROW .. "', or '/biome rows off' for one row; add 'second' for the second banner.")
end)

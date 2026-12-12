-- Marks: a green border on gear whose bonus counts where you stand - in the bag windows, in the bank
-- window, on the character sheet.
--
-- The borders are textures on frames of our own (one holder per Blizzard window, a child of it, so that
-- it shows and hides with the window). Blizzard's item buttons are only ASKED which bag slot they show;
-- nothing of theirs is written, scripted, moved or re-parented. What sits in a slot is asked of the
-- container API, so with nothing boosted in the bags not one of Blizzard's frames is touched.
--
-- No timer: the borders are redone when the biome changes, when the bags' contents or the worn gear
-- change, and when Blizzard lays its bag windows out (a post-hook on the global function it ends every
-- layout with). The bank shows a tab at a time and says nothing when the tab changes, so while the bank
-- is open a mouse click redoes its borders a frame later.
local _, ns = ...

local Marks = {}
ns.Marks = Marks

local COLOR = { 0.25, 1.0, 0.5 }
local THICK, INSET = 3, 1
local SIDES = { "top", "bottom", "left", "right" }

-- The glow: over each bordered slot, light that breathes. The border itself stays steady, so the mark
-- never blinks out. A slot's light is up to three layers, each added to what is under it:
--   a wash   green light over the whole icon, inside the border
--   a glow   the game's own "new item" bag glow, round the inside of the slot
--   a halo   a soft bright frame reaching past the slot's edge (the art the game drew round an equipped
--            item on an action bar) - where the client has that file; it is asked first
-- All the lights of a window sit on ONE frame of our own and it is that frame's alpha that is animated:
-- one animation per window however many slots glow, and all of them in step.
local GLOW_ATLAS = "bags-glow-white"
local HALO_FILE = "Interface\\Buttons\\UI-ActionButton-Border"
local HALO_OUT = 13                  -- how far the halo's art reaches past the slot, each side
local WASH = 0.25                    -- how strong the wash is at the swell
local GLOW_LOW = 0.45                -- how far the light ebbs
local GLOW_BEAT = 0.7                -- seconds from ebb to swell

Marks.stats = { passes = 0, bags = 0, bank = 0, character = 0, glowArt = "none yet", halo = false }
Marks.hooked = false

------------------------------------------------------------------------
-- Borders
------------------------------------------------------------------------
local surfaces = {} -- [window] = { holder, glowHolder, pulse, borders = {}, shown = 0 }

local function isFrame(value)
    return type(value) == "table" and type(value.GetObjectType) == "function"
end

local function moving()
    return ns:GetOption("motion") ~= false
end

-- the window's glow breathes while it has something to light, and rests otherwise
local function breathe(surface)
    local pulse = surface.pulse
    if not pulse then
        return
    end
    if surface.shown > 0 and moving() then
        if not pulse:IsPlaying() then
            pulse:Play()
        end
    elseif pulse:IsPlaying() then
        pulse:Stop()
    end
end

local function surfaceOf(window)
    local surface = surfaces[window]
    if not surface then
        local holder = CreateFrame("Frame", nil, window)
        holder:SetAllPoints(window)
        if holder.EnableMouse then
            holder:EnableMouse(false)
        end
        local glowHolder = CreateFrame("Frame", nil, holder)
        glowHolder:SetAllPoints(holder)
        if glowHolder.EnableMouse then
            glowHolder:EnableMouse(false)
        end
        surface = { holder = holder, glowHolder = glowHolder, borders = {}, shown = 0, window = window }
        if type(glowHolder.CreateAnimationGroup) == "function" then
            local pulse = glowHolder:CreateAnimationGroup()
            pulse:SetLooping("BOUNCE")
            local alpha = pulse:CreateAnimation("Alpha")
            alpha:SetFromAlpha(GLOW_LOW)
            alpha:SetToAlpha(1)
            alpha:SetDuration(GLOW_BEAT)
            alpha:SetSmoothing("IN_OUT")
            surface.pulse = pulse
        end
        -- the client stops the animations of what is hidden: when the window comes back, so does the glow
        glowHolder:SetScript("OnShow", function()
            ns.SafeCall(breathe, surface)
        end)
        surfaces[window] = surface
    end
    return surface
end

-- which art this client has, asked once: the game's bag glow (or the wash alone), and the halo's file
local art

local function decideArt(texture)
    local api = type(C_Texture) == "table" and C_Texture or nil
    local info = api and ns.First(api.GetAtlasInfo, GLOW_ATLAS)
    local file = ns.ReadableNumber(ns.First(GetFileIDFromPath, HALO_FILE))
    art = {
        atlas = type(info) == "table" and type(texture.SetAtlas) == "function",
        halo = file ~= nil and file > 0, -- (a file the client lacks is never drawn: it would show as a green square)
    }
    Marks.stats.glowArt = art.atlas and "atlas" or "wash"
    Marks.stats.halo = art.halo
end

-- the lights of one slot: { { texture, out = how far past the slot's edge it reaches (negative: inside) } }
local function buildLights(surface)
    local lights = {}
    local function add(out)
        local texture = surface.glowHolder:CreateTexture(nil, "OVERLAY")
        texture:SetBlendMode("ADD")
        lights[#lights + 1] = { texture = texture, out = out }
        return texture
    end
    local wash = add(-(INSET + THICK))
    wash:SetColorTexture(COLOR[1], COLOR[2], COLOR[3], WASH)
    if not art then
        decideArt(wash)
    end
    if art.atlas then
        local glow = add(0)
        glow:SetAtlas(GLOW_ATLAS)
        glow:SetVertexColor(COLOR[1], COLOR[2], COLOR[3], 1)
    end
    if art.halo then
        local halo = add(HALO_OUT)
        halo:SetTexture(HALO_FILE)
        halo:SetVertexColor(COLOR[1], COLOR[2], COLOR[3], 1)
    end
    return lights
end

local function place(surface, index, button)
    local item = surface.borders[index]
    if not item then
        item = {}
        for _, side in ipairs(SIDES) do
            item[side] = surface.holder:CreateTexture(nil, "OVERLAY")
            item[side]:SetColorTexture(COLOR[1], COLOR[2], COLOR[3], 0.95)
        end
        item.lights = buildLights(surface)
        surface.borders[index] = item
    end
    if item.button ~= button then
        for _, light in ipairs(item.lights) do
            light.texture:ClearAllPoints()
            light.texture:SetPoint("TOPLEFT", button, "TOPLEFT", -light.out, light.out)
            light.texture:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", light.out, -light.out)
        end
        item.top:ClearAllPoints()
        item.top:SetPoint("TOPLEFT", button, "TOPLEFT", INSET, -INSET)
        item.top:SetPoint("TOPRIGHT", button, "TOPRIGHT", -INSET, -INSET)
        item.top:SetHeight(THICK)
        item.bottom:ClearAllPoints()
        item.bottom:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", INSET, INSET)
        item.bottom:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -INSET, INSET)
        item.bottom:SetHeight(THICK)
        item.left:ClearAllPoints()
        item.left:SetPoint("TOPLEFT", button, "TOPLEFT", INSET, -INSET)
        item.left:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", INSET, INSET)
        item.left:SetWidth(THICK)
        item.right:ClearAllPoints()
        item.right:SetPoint("TOPRIGHT", button, "TOPRIGHT", -INSET, -INSET)
        item.right:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -INSET, INSET)
        item.right:SetWidth(THICK)
        item.button = button
    end
    for _, side in ipairs(SIDES) do
        item[side]:Show()
    end
    local lit = moving() -- '/biome motion off': the border alone, still
    for _, light in ipairs(item.lights) do
        light.texture:SetShown(lit)
    end
end

local function hideFrom(surface, first)
    for index = first, surface.shown do
        for _, side in ipairs(SIDES) do
            surface.borders[index][side]:Hide()
        end
        for _, light in ipairs(surface.borders[index].lights) do
            light.texture:Hide()
        end
    end
end

-- draw borders on these buttons of one window (an empty list clears it)
local function draw(window, buttons)
    local surface = surfaces[window]
    if not surface then
        if #buttons == 0 then
            return
        end
        surface = surfaceOf(window)
    end
    for index, button in ipairs(buttons) do
        place(surface, index, button)
    end
    if #buttons > 0 then
        -- above the item buttons: a border over the icon, not behind it
        local level = ns.ReadableNumber(ns.First(buttons[1].GetFrameLevel, buttons[1]))
        if level then
            surface.holder:SetFrameLevel(level + 2)
        end
    end
    hideFrom(surface, #buttons + 1)
    surface.shown = #buttons
    breathe(surface)
end

local function clear(kind)
    for _, surface in pairs(surfaces) do
        if surface.kind == kind then
            hideFrom(surface, 1)
            surface.shown = 0
            breathe(surface)
        end
    end
end

-- the windows' glow animations: how many there are, how many run (for the report and the tests)
function Marks.Glowing(kind)
    local out = { pulses = 0, playing = 0, lit = 0, groups = {} }
    for _, surface in pairs(surfaces) do
        if surface.kind == kind then
            out.lit = out.lit + (moving() and surface.shown or 0)
            if surface.pulse then
                out.pulses = out.pulses + 1
                out.groups[#out.groups + 1] = surface.pulse
                if surface.pulse:IsPlaying() then
                    out.playing = out.playing + 1
                end
            end
        end
    end
    return out
end

-- the buttons with a border now, per window kind (for the report and the tests)
function Marks.Shown(kind)
    local out = {}
    for _, surface in pairs(surfaces) do
        if surface.kind == kind then
            for index = 1, surface.shown do
                out[#out + 1] = surface.borders[index].button
            end
        end
    end
    return out
end

local function shown(frame)
    return isFrame(frame) and ns.First(frame.IsShown, frame) == true
end

------------------------------------------------------------------------
-- The character sheet
------------------------------------------------------------------------
local SLOT_BUTTONS = {
    { "CharacterHeadSlot", 1 }, { "CharacterNeckSlot", 2 }, { "CharacterShoulderSlot", 3 },
    { "CharacterShirtSlot", 4 }, { "CharacterChestSlot", 5 }, { "CharacterWaistSlot", 6 },
    { "CharacterLegsSlot", 7 }, { "CharacterFeetSlot", 8 }, { "CharacterWristSlot", 9 },
    { "CharacterHandsSlot", 10 }, { "CharacterFinger0Slot", 11 }, { "CharacterFinger1Slot", 12 },
    { "CharacterTrinket0Slot", 13 }, { "CharacterTrinket1Slot", 14 }, { "CharacterBackSlot", 15 },
    { "CharacterMainHandSlot", 16 }, { "CharacterSecondaryHandSlot", 17 }, { "CharacterRangedSlot", 18 },
    { "CharacterTabardSlot", 19 },
}

function Marks:Character()
    local window = _G.PaperDollFrame
    if not isFrame(window) then
        return
    end
    local buttons = {}
    if ns:GetOption("character") then
        for _, entry in ipairs(SLOT_BUTTONS) do
            local button = _G[entry[1]]
            local item = isFrame(button) and ns.ReadableNumber(ns.First(GetInventoryItemID, "player", entry[2]))
            if item and ns.Gear:IsActive(item) then
                buttons[#buttons + 1] = button
            end
        end
    end
    if #buttons == 0 and not surfaces[window] then
        return
    end
    draw(window, buttons)
    surfaces[window].kind = "character"
    self.stats.character = #buttons
end

------------------------------------------------------------------------
-- The bag windows
------------------------------------------------------------------------
local BAG_WINDOWS = { "ContainerFrameCombinedBags" }
for index = 1, 13 do
    BAG_WINDOWS[#BAG_WINDOWS + 1] = "ContainerFrame" .. index
end

function Marks:Bags()
    local wanted, count = {}, 0
    if ns:GetOption("bags") then
        wanted, count = ns.Gear:ActiveInBags()
    end
    self.stats.bags = 0
    if count == 0 then
        clear("bags") -- nothing boosted in the bags: none of Blizzard's frames is asked anything
        return
    end
    for _, name in ipairs(BAG_WINDOWS) do
        local window = _G[name]
        if shown(window) then
            local buttons = {}
            local items = window.Items
            if not ns.IsSecret(items) and type(items) == "table" then
                for _, button in ipairs(items) do
                    if isFrame(button) and type(button.GetBagID) == "function" then
                        local bag = ns.ReadableNumber(ns.First(button.GetBagID, button))
                        local slot = ns.ReadableNumber(ns.First(button.GetID, button))
                        if bag and slot and wanted[bag .. ":" .. slot] and shown(button) then
                            buttons[#buttons + 1] = button
                        end
                    end
                end
            end
            if #buttons > 0 or surfaces[window] then
                draw(window, buttons)
                surfaces[window].kind = "bags"
                self.stats.bags = self.stats.bags + #buttons
            end
        elseif surfaces[window] then
            draw(window, {})
        end
    end
end

------------------------------------------------------------------------
-- The bank window
------------------------------------------------------------------------
-- The bank says when it opens; from then on its panel is asked whether it is still there, and the first
-- "no" ends the asking - so with the bank closed a mouse click or a bag change reads none of its frames.
local bankOpen = false

local function bankPanel()
    if not bankOpen then
        return nil
    end
    local panel = _G.BankPanel
    if shown(panel) then
        return panel
    end
    bankOpen = false
    return nil
end

function Marks:Bank()
    local panel = bankPanel()
    self.stats.bank = 0
    if not panel then
        return -- closed: its borders are children of the panel and went with it
    end
    local buttons = {}
    local pool = panel.itemButtonPool
    local api = type(C_Container) == "table" and C_Container or nil
    if ns:GetOption("bank") and api and not ns.IsSecret(pool) and type(pool) == "table"
        and type(pool.EnumerateActive) == "function" then
        local ok = pcall(function()
            for button in pool:EnumerateActive() do
                if isFrame(button) and type(button.GetBankTabID) == "function"
                    and type(button.GetContainerSlotID) == "function" then
                    local tab = ns.ReadableNumber(ns.First(button.GetBankTabID, button))
                    local slot = ns.ReadableNumber(ns.First(button.GetContainerSlotID, button))
                    local item = tab and slot and ns.ReadableNumber(ns.First(api.GetContainerItemID, tab, slot))
                    if item and ns.Gear:IsActive(item) then
                        buttons[#buttons + 1] = button
                    end
                end
            end
        end)
        if not ok then
            buttons = {}
        end
    end
    if #buttons == 0 and not surfaces[panel] then
        return
    end
    draw(panel, buttons)
    surfaces[panel].kind = "bank"
    self.stats.bank = #buttons
end

------------------------------------------------------------------------
-- Wiring
------------------------------------------------------------------------
function Marks:All()
    self.stats.passes = self.stats.passes + 1
    self:Character()
    self:Bags()
    self:Bank()
end

local function all()
    ns.SafeCall(Marks.All, Marks)
end

local function bags()
    ns.SafeCall(Marks.Bags, Marks)
    ns.SafeCall(Marks.Bank, Marks)
end

local function bank()
    ns.SafeCall(Marks.Bank, Marks)
end

local function bankSoon()
    bankOpen = true
    bank()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(0, bank) -- the window fills its buttons after it says it opened
    end
end

ns:Listen("LOGIN", function()
    -- Blizzard ends every layout of its bag windows with this global: opening, closing, a bag swapped.
    -- (A hook on a GLOBAL function; this family never hooks a method of a Blizzard frame.)
    if not Marks.hooked and type(hooksecurefunc) == "function" and type(_G.UpdateContainerFrameAnchors) == "function" then
        if pcall(hooksecurefunc, "UpdateContainerFrameAnchors", function()
            ns.SafeCall(Marks.Bags, Marks)
        end) then
            Marks.hooked = true
        end
    end
    all()
end)
ns:Listen("BIOME_CHANGED", all)
ns:Listen("GEAR_CHANGED", all)
ns:Listen("OPTION_CHANGED", all)
ns:On("BAG_UPDATE_DELAYED", bags)
ns:On("PLAYERBANKSLOTS_CHANGED", bank)
ns:On("BANKFRAME_OPENED", bankSoon)
ns:On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, kind)
    kind = ns.ReadableNumber(kind)
    local kinds = type(Enum) == "table" and Enum.PlayerInteractionType
    if kind and type(kinds) == "table" and (kind == kinds.Banker or kind == kinds.CharacterBanker or kind == kinds.AccountBanker) then
        bankSoon()
    end
end)
ns:On("GLOBAL_MOUSE_UP", function()
    if bankPanel() then
        bankSoon() -- a bank tab was perhaps clicked: the window shows other slots now
    end
end)

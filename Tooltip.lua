-- Tooltip: a green line on the tooltip of gear whose bonus counts where you stand. Gear whose bonus does
-- not count here gets no line. Two grey lines remain, both things the game does not say itself: a set
-- bonus whose place counts but of which too few pieces are worn, and a biome that has no place yet.
--
-- TooltipDataProcessor.AddTooltipPostCall is Blizzard's sanctioned hook for addons; the tooltip is only
-- given one more line (never owned, cleared, shown or hidden by us). The tooltip's own lines, handed to
-- the hook, are what is read for gear the tables do not know.
local _, ns = ...

local Tooltip = {}
ns.Tooltip = Tooltip

Tooltip.stats = { seen = 0, lines = 0, active = 0 }
Tooltip.hooked = false

local GOOD = { 0.25, 1.0, 0.5 }
local DULL = { 0.62, 0.62, 0.62 }

-- the lines for an item: { { text, good }, ... } or nil
function Tooltip.Lines(item, lines)
    local state = ns.Gear:State(item, lines)
    if not state then
        return nil
    end
    local out = {}
    for _, part in ipairs(state.parts) do
        -- a bonus that does not count here gets no line: the item's own text already names its place
        if part.active or part.here or ns.Gear.Nowhere(part) then
            local text, good = ns.Gear.Describe(part)
            out[#out + 1] = { text = text, good = good }
        end
    end
    return #out > 0 and out or nil
end

local function add(tooltip, data)
    if not ns:GetOption("tooltip") then
        return
    end
    if ns.IsSecret(data) or type(data) ~= "table" or type(tooltip) ~= "table" or type(tooltip.AddLine) ~= "function" then
        return
    end
    local item = ns.ReadableNumber(data.id)
    if not item then
        return
    end
    Tooltip.stats.seen = Tooltip.stats.seen + 1
    local lines = Tooltip.Lines(item, data.lines)
    if not lines then
        return
    end
    for _, line in ipairs(lines) do
        local c = line.good and GOOD or DULL
        tooltip:AddLine(line.text, c[1], c[2], c[3])
        Tooltip.stats.lines = Tooltip.stats.lines + 1
        if line.good then
            Tooltip.stats.active = Tooltip.stats.active + 1
        end
    end
end
Tooltip.Add = add

ns:Listen("LOGIN", function()
    local kind = type(Enum) == "table" and type(Enum.TooltipDataType) == "table" and Enum.TooltipDataType.Item
    if Tooltip.hooked or kind == nil or type(TooltipDataProcessor) ~= "table"
        or type(TooltipDataProcessor.AddTooltipPostCall) ~= "function" then
        return
    end
    TooltipDataProcessor.AddTooltipPostCall(kind, function(tooltip, data)
        ns.SafeCall(add, tooltip, data)
    end)
    Tooltip.hooked = true
end)

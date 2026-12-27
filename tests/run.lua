-- Scenario tests for AKForeverBiomes: lua tests/run.lua  (from the addon's folder)
package.path = "tests/?.lua;" .. package.path
local Mock = require("wowmock")

local passed, failures = 0, {}

local function check(condition, message)
    if not condition then
        error(message or "check failed", 2)
    end
end

local function equal(actual, expected, message)
    if actual ~= expected then
        error((message and (message .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
    end
end

local function scenario(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok and #Mock.errors > 0 then
        ok, err = false, "the addon raised an error: " .. tostring(Mock.errors[1])
    end
    if ok and #Mock.violations > 0 then
        ok, err = false, "the addon changed something of Blizzard's: " .. tostring(Mock.violations[1])
    end
    if ok then
        passed = passed + 1
        Mock.realPrint("  ok    " .. name)
    else
        failures[#failures + 1] = name
        Mock.realPrint("  FAIL  " .. name .. "\n          " .. tostring(err):gsub("\n", "\n          "))
    end
end

-- a fresh client; prepare(state) sets the world up before the character logs in (in Elwynn Forest unless
-- the scenario says otherwise)
local function start(options, prepare)
    local ns, state = Mock.install(options)
    if prepare then
        prepare(state)
    end
    Mock.login()
    return ns, state
end

local function printed(text)
    for _, line in ipairs(Mock.printed) do
        if Mock.plain(line):find(text, 1, true) then
            return true
        end
    end
    return false
end

local function has(list, text)
    for _, line in ipairs(list) do
        local words = type(line) == "table" and line.text or line
        if Mock.plain(words):find(text, 1, true) then
            return true
        end
    end
    return false
end

-- items of the addon's table used below
local FROZEN_HEART = 249469   -- Snowy
local MOLTEN_HEART = 249470   -- Volcanic
local UTHERS = 11302          -- Wasteland and Haunted
local STAFF_OF_WESTFALL = 2042 -- Westfall, The Deadmines, Elwynn Forest, Redridge Mountains
local RIDER = { 284102, 284101, 284100 } -- Rider of the Plaguelands: 2 pieces, the Plaguelands and Stratholme
local TRINKET0, TRINKET1, CHEST, LEGS, MAINHAND = 13, 14, 5, 7, 16

Mock.realPrint("AKForeverBiomes scenarios")

------------------------------------------------------------------------
-- The data
------------------------------------------------------------------------
scenario("the data holds together: every biome, every item and every set points at something that exists", function()
    local ns = start()
    local data = ns.Data
    equal(#data.biomes, 10)
    local keys = {}
    for _, biome in ipairs(data.biomes) do
        check(type(biome.key) == "string" and type(biome.name) == "string" and type(biome.short) == "string")
        check(not keys[biome.key], "a biome key twice: " .. biome.key)
        keys[biome.key] = true
        check(#biome.words > 0, biome.key .. " has no tooltip word")
        if biome.key ~= "volcanic" then
            check(#biome.areas > 3, biome.key .. " has no areas")
        end
        check(ns.Where.COLORS[biome.key], biome.key .. " has no colour")
    end
    local function valid(where, what)
        check(#where > 0, what .. " names no place")
        for _, entry in ipairs(where) do
            if type(entry) == "string" then
                check(keys[entry], what .. " names an unknown biome " .. entry)
            else
                check(type(data.zones[entry]) == "table" and #data.zones[entry] > 0, what .. " names an unknown zone list")
            end
        end
    end
    local items = 0
    for item, where in pairs(data.items) do
        items = items + 1
        valid(where, "item " .. item)
    end
    check(items >= 60, "the item table is short: " .. items)
    for _, set in ipairs(data.sets) do
        valid(set.where, set.name)
        check(set.need >= 2 and #set.items >= set.need, set.name)
    end
    for area, parent in pairs(data.parents) do
        check(data.names[area] and data.names[parent], "a sub-area or its zone has no name: " .. area)
    end
end)

------------------------------------------------------------------------
-- Where you stand
------------------------------------------------------------------------
scenario("the banner under the minimap names the biome of the zone you log in to", function()
    start()
    equal(Mock.bannerLine(), "Forest")
    local label = _G.AKForeverBiomesBanner
    equal(label.__parent, _G.UIParent, "a frame of the screen (it can be dragged anywhere), not a child of the cluster that sizes itself from its children")
    local point, relative, relativePoint, x, y = label:GetPoint(1)
    equal(point, "TOP"); equal(relative, _G.Minimap); equal(relativePoint, "BOTTOM")
    equal(x, 0); equal(y, -6, "just under the minimap")
    equal(#label.__points, 1)
end)

scenario("the game's own coordinates line under the minimap pushes the banner a row down; a moved banner stays put", function()
    local _, state = start()
    local label = _G.AKForeverBiomesBanner
    equal(select(5, label:GetPoint(1)), -6)
    state.coords = "1"
    Mock.fire("CVAR_UPDATE", "minimapShowPlayerCoords", "1")
    equal(select(5, label:GetPoint(1)), -22)
    Mock.drag(label, 212, 309, true)
    state.coords = "0"
    Mock.fire("CVAR_UPDATE", "minimapShowPlayerCoords", "0")
    equal(select(5, label:GetPoint(1)), 300, "where it was dropped")
end)

scenario("the banner is drawn above the bars of its layer, so one dragged onto a bar can be seen and dragged away again", function()
    start()
    local label = _G.AKForeverBiomesBanner
    equal(label.__strata, "MEDIUM", "with the bars, under the windows of a higher layer")
    check((label.__level or 0) >= 50, "above an action bar or an XP bar on the same spot: level " .. tostring(label.__level))
    Mock.slash("diag")
    equal(_G.AKForeverBiomesDB.report.display.place.level, label.__level, "kept for the report")
end)

scenario("a zone of several biomes shows them all, and the line follows you from zone to zone", function()
    local ns = start()
    Mock.travel("Winterspring")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    Mock.travel("Tanaris")
    equal(Mock.bannerLine(), "Wasteland, Desert")
    Mock.travel("Eastern Plaguelands")
    equal(Mock.bannerLine(), "Forest, Wasteland, Haunted")
    equal(ns.Where.stats.changes, 4, "one change per new biome set, the login's included")
end)

scenario("a town inside a zone adds its own biome while you are in it - and only in its own zone", function()
    start()
    Mock.travel("Winterspring", "Everlook", nil, "ZONE_CHANGED")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain, City")
    Mock.travel("Winterspring", "Frostfire Hot Springs", nil, "ZONE_CHANGED")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    -- a sub-zone that merely shares the town's name, in another zone
    Mock.travel("Tanaris", "Everlook", nil, "ZONE_CHANGED")
    equal(Mock.bannerLine(), "Wasteland, Desert")
end)

scenario("a dungeon is known by its map even when its name is not the one in the data", function()
    local ns = start()
    Mock.travel("Die Todesminen", "", { instance = 36 })
    equal(Mock.bannerLine(), "Cavern, City")
    equal(ns.Where.here.areas[1581], "instance")
    -- the same map id out in the world (not inside an instance) proves nothing
    Mock.travel("Somewhere", "", { worldMap = 36 })
    equal(Mock.bannerLine(), "No biome")
end)

scenario("a town's name as the ZONE's name is not the town: it counts as a sub-zone only", function()
    start()
    Mock.travel("Everlook")
    equal(Mock.bannerLine(), "No biome")
end)

scenario("inside a building the spot you stand on still says which town it is", function()
    local ns = start()
    Mock.travel("Stranglethorn Vale", "The Salty Sailor Tavern", { areas = { 35 } }, "ZONE_CHANGED_INDOORS")
    equal(Mock.bannerLine(), "Forest, Mountain, City")
    equal(ns.Where.here.areas[35], "position")
    -- an area the data does not know changes nothing
    Mock.travel("Stranglethorn Vale", "Somewhere", { areas = { 99999 } }, "ZONE_CHANGED")
    equal(Mock.bannerLine(), "Forest, Mountain")
end)

scenario("another language's client: the places are known by the names that client gives them", function()
    start(nil, function(state)
        state.rename[618] = "Winterquell"
        state.rename[2255] = "Ewige Warte"
        state.zone = "Winterquell"
    end)
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    Mock.travel("Winterquell", "Ewige Warte", nil, "ZONE_CHANGED")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain, City")
    Mock.travel("Winterspring") -- the English name means nothing to this client
    equal(Mock.bannerLine(), "No biome")
end)

scenario("an area the client does not name falls back on the data's English name", function()
    start(nil, function(state)
        state.nameless[12] = true
    end)
    equal(Mock.bannerLine(), "Forest")
end)

scenario("a place of no biome says so, in grey", function()
    start(nil, function(state)
        state.zone = "The Great Sea"
    end)
    equal(Mock.bannerLine(), "No biome")
    local color = _G.AKForeverBiomesBanner.names[1].__textColor
    check(color[1] == color[2] and color[2] == color[3] and color[1] < 0.7, "grey")
    equal(Mock.bannerArt().diamonds, 0)
end)

scenario("zone names the client keeps secret, or cannot give yet, are not looked at", function()
    local ns, state = start(nil, function(state)
        state.zoneMode = "secret"
    end)
    equal(Mock.bannerLine(), "No biome")
    state.zoneMode = "error"
    Mock.fire("ZONE_CHANGED")
    equal(Mock.bannerLine(), "No biome")
    state.zoneMode = "ok"
    Mock.fire("ZONE_CHANGED")
    equal(Mock.bannerLine(), "Forest")
    local count = 0
    for _ in pairs(ns.errors) do count = count + 1 end
    equal(count, 0)
end)

scenario("Shift-drag moves the banner and the place is kept for the next session", function()
    start()
    local label = _G.AKForeverBiomesBanner
    check(Mock.drag(label, 212, 309, true), "Shift held: the banner moves")
    local point, relative, relativePoint, x, y = label:GetPoint(1)
    equal(point, "BOTTOM"); equal(relative, _G.UIParent); equal(relativePoint, "BOTTOM")
    equal(x, 212 - 512, "its middle, counted from the middle of the screen"); equal(y, 300, "its bottom edge")
    equal(#label.__points, 1)
    local saved = _G.AKForeverBiomesDB
    equal(saved.place.x, -300); equal(saved.place.y, 300)
    -- the words change: the banner grows round the same spot
    Mock.travel("Winterspring")
    equal(select(4, label:GetPoint(1)), -300); equal(select(5, label:GetPoint(1)), 300)
    -- the next session
    start({ db = saved })
    label = _G.AKForeverBiomesBanner
    equal(select(4, label:GetPoint(1)), -300); equal(select(5, label:GetPoint(1)), 300)
    equal(#Mock.errors, 0)
end)

scenario("a drag without Shift moves nothing: the banner cannot be knocked out of place", function()
    start()
    local label = _G.AKForeverBiomesBanner
    check(not Mock.drag(label, 212, 309, false))
    equal(select(2, label:GetPoint(1)), _G.Minimap); equal(select(5, label:GetPoint(1)), -6)
    equal(_G.AKForeverBiomesDB.place, nil, "nothing was saved")
end)

scenario("'/biome place reset' puts a moved banner back under the minimap", function()
    start()
    local label = _G.AKForeverBiomesBanner
    Mock.drag(label, 800, 600, true)
    equal(select(5, label:GetPoint(1)), 591)
    Mock.slash("place")
    check(printed("Hold Shift and drag"), "the bare command says how")
    equal(select(5, label:GetPoint(1)), 591, "and moves nothing")
    Mock.slash("place reset")
    check(printed("back under the minimap"))
    equal(select(1, label:GetPoint(1)), "TOP"); equal(select(2, label:GetPoint(1)), _G.Minimap)
    equal(select(5, label:GetPoint(1)), -6); equal(#label.__points, 1)
    equal(_G.AKForeverBiomesDB.place, nil)
    -- a saved place that is no place (a file edited by hand) is not followed
    local saved = _G.AKForeverBiomesDB
    saved.place = { x = "left" }
    start({ db = saved })
    equal(select(2, _G.AKForeverBiomesBanner:GetPoint(1)), _G.Minimap); equal(select(5, _G.AKForeverBiomesBanner:GetPoint(1)), -6)
    equal(#Mock.errors, 0)
end)

scenario("'/biome minimap off' takes the banner away and 'on' brings it back; the choice is saved", function()
    local ns = start()
    Mock.slash("minimap off")
    equal(Mock.bannerLine(), nil)
    Mock.travel("Winterspring")
    equal(Mock.bannerLine(), nil, "stays away across zones")
    local saved = _G.AKForeverBiomesDB
    equal(saved.options.minimap, false)
    Mock.slash("minimap on")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    -- the next session starts with what was saved
    saved.options.minimap = false
    start({ db = saved })
    equal(Mock.bannerLine(), nil)
    local _ = ns
end)

scenario("a moved banner needs no minimap; one that was never moved has nothing to sit under without it", function()
    start({ noMinimap = true })
    equal(Mock.bannerLine(), nil)
    start({ noMinimap = true, db = { place = { x = -300, y = 300 } } })
    equal(Mock.bannerLine(), "Forest")
    equal(select(2, _G.AKForeverBiomesBanner:GetPoint(1)), _G.UIParent)
    equal(#Mock.errors, 0)
end)

------------------------------------------------------------------------
-- The second banner
------------------------------------------------------------------------
scenario("there is no second banner until it is asked for", function()
    start()
    equal(_G.AKForeverBiomesSecondBanner, nil, "not even made")
    equal(Mock.bannerLine(true), nil)
    Mock.travel("Winterspring")
    equal(_G.AKForeverBiomesSecondBanner, nil)
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
end)

scenario("'/biome second on' adds a second banner under the target frame; the one under the minimap stays as it is", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    Mock.slash("second on")
    check(printed("a second banner to Shift-drag anywhere (it starts under the target frame): on."), table.concat(Mock.printed, " / "))
    equal(Mock.bannerLine(true), "Forest, Snowy, Mountain", "the same words")
    local second, first = _G.AKForeverBiomesSecondBanner, _G.AKForeverBiomesBanner
    check(second ~= first, "a frame of its own")
    equal(second.__parent, _G.UIParent, "a frame of the screen: shown with or without a target")
    local point, relative, relativePoint, x, y = second:GetPoint(1)
    equal(point, "TOP"); equal(relative, _G.TargetFrame); equal(relativePoint, "BOTTOM")
    equal(x, 0); equal(y, -4, "just under the target frame")
    equal(#second.__points, 1)
    equal(second.__strata, first.__strata); equal(second.__level, first.__level)
    -- the same look: the plate, the hairlines, a diamond between two names
    local art, firstArt = Mock.bannerArt(true), Mock.bannerArt()
    equal(art.diamonds, 2); equal(art.pieces, firstArt.pieces); equal(art.fading, firstArt.fading)
    -- the first banner is where it was
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    equal(select(2, first:GetPoint(1)), _G.Minimap); equal(select(5, first:GetPoint(1)), -6)
    -- both follow you from zone to zone
    Mock.travel("Tanaris")
    equal(Mock.bannerLine(true), "Wasteland, Desert"); equal(Mock.bannerLine(), "Wasteland, Desert")
    Mock.travel("Stormwind City")
    equal(Mock.bannerLine(true), Mock.bannerLine())
    equal(#Mock.violations, 0, "the target frame is only read: " .. tostring(Mock.violations[1]))
end)

scenario("the second banner is Shift-dragged on its own: each banner's place is saved apart, for the next session", function()
    start()
    Mock.slash("second on")
    local second, first = _G.AKForeverBiomesSecondBanner, _G.AKForeverBiomesBanner
    check(not Mock.drag(second, 300, 409, false), "without Shift it stays put")
    equal(select(2, second:GetPoint(1)), _G.TargetFrame)
    check(Mock.drag(second, 300, 409, true), "Shift held: it moves")
    local point, relative, relativePoint, x, y = second:GetPoint(1)
    equal(point, "BOTTOM"); equal(relative, _G.UIParent); equal(relativePoint, "BOTTOM")
    equal(x, 300 - 512); equal(y, 400)
    local saved = _G.AKForeverBiomesDB
    equal(saved.place2.x, -212); equal(saved.place2.y, 400)
    equal(saved.place, nil, "the first banner's place is not touched")
    equal(select(2, first:GetPoint(1)), _G.Minimap)
    -- the first one is moved too: two places, side by side
    Mock.drag(first, 700, 209, true)
    equal(saved.place.x, 188); equal(saved.place.y, 200)
    equal(saved.place2.x, -212); equal(saved.place2.y, 400)
    -- the words change: each grows round its own spot
    Mock.travel("Winterspring")
    equal(select(4, second:GetPoint(1)), -212); equal(select(5, second:GetPoint(1)), 400)
    equal(select(4, first:GetPoint(1)), 188); equal(select(5, first:GetPoint(1)), 200)
    -- the next session: the switch and both places are kept
    equal(saved.options.second, true)
    start({ db = saved })
    equal(Mock.bannerLine(true), "Forest")
    equal(select(4, _G.AKForeverBiomesSecondBanner:GetPoint(1)), -212); equal(select(5, _G.AKForeverBiomesSecondBanner:GetPoint(1)), 400)
    equal(select(4, _G.AKForeverBiomesBanner:GetPoint(1)), 188)
    equal(#Mock.errors, 0)
end)

scenario("'/biome place reset second' puts the second banner back under the target frame and leaves the first one's place alone", function()
    start()
    Mock.slash("second on")
    local second, first = _G.AKForeverBiomesSecondBanner, _G.AKForeverBiomesBanner
    Mock.drag(second, 300, 409, true)
    Mock.drag(first, 700, 209, true)
    Mock.slash("place reset second")
    check(printed("The second banner is back under the target frame."), table.concat(Mock.printed, " / "))
    equal(select(2, second:GetPoint(1)), _G.TargetFrame); equal(select(5, second:GetPoint(1)), -4); equal(#second.__points, 1)
    local saved = _G.AKForeverBiomesDB
    equal(saved.place2, nil)
    equal(saved.place.x, 188, "the first banner stays where it was dropped")
    equal(select(2, first:GetPoint(1)), _G.UIParent)
    -- and the other way round: the plain reset is the first banner's alone
    Mock.drag(second, 300, 409, true)
    Mock.slash("place reset")
    equal(select(2, first:GetPoint(1)), _G.Minimap)
    equal(saved.place2.y, 400); equal(select(2, second:GetPoint(1)), _G.UIParent)
    -- asked while the second banner is off: the place is forgotten, and the answer says how to show it
    Mock.slash("second off")
    Mock.slash("place reset second")
    check(printed("'/biome second on' shows it."))
    equal(saved.place2, nil); equal(Mock.bannerLine(true), nil)
    -- a saved place that is no place (a file edited by hand) is not followed
    saved.place2 = { x = 10 }
    saved.options.second = true
    start({ db = saved })
    equal(select(2, _G.AKForeverBiomesSecondBanner:GetPoint(1)), _G.TargetFrame)
    equal(#Mock.errors, 0)
end)

scenario("each banner has its own switch: either one can be shown without the other", function()
    start()
    Mock.slash("second on")
    Mock.slash("minimap off")
    equal(Mock.bannerLine(), nil); equal(Mock.bannerLine(true), "Forest", "the second one alone")
    Mock.travel("Winterspring")
    equal(Mock.bannerLine(), nil); equal(Mock.bannerLine(true), "Forest, Snowy, Mountain")
    Mock.slash("second off")
    equal(Mock.bannerLine(true), nil)
    Mock.travel("Tanaris")
    equal(Mock.bannerLine(true), nil, "stays away across zones")
    Mock.slash("minimap on")
    equal(Mock.bannerLine(), "Wasteland, Desert"); equal(Mock.bannerLine(true), nil)
    Mock.slash("second on")
    equal(Mock.bannerLine(true), "Wasteland, Desert")
    Mock.slash("second")
    check(printed("a second banner to Shift-drag anywhere (it starts under the target frame): on."))
end)

scenario("a screen without the game's target frame: the second banner starts under the top of the screen, and can be dragged from there", function()
    start({ noTargetFrame = true })
    Mock.slash("second on")
    equal(Mock.bannerLine(true), "Forest")
    local second = _G.AKForeverBiomesSecondBanner
    local point, relative, relativePoint, x, y = second:GetPoint(1)
    equal(point, "TOP"); equal(relative, _G.UIParent); equal(relativePoint, "TOP"); equal(x, 0); equal(y, -140)
    Mock.slash("place reset second")
    check(printed("The second banner is back at the top of the screen."))
    check(Mock.drag(second, 300, 409, true))
    equal(_G.AKForeverBiomesDB.place2.y, 400)
    -- a target frame that has no place on the screen (another addon took it off) is not hung under either
    local _, state = start()
    _G.TargetFrame.__center = nil
    Mock.slash("second on")
    equal(select(2, _G.AKForeverBiomesSecondBanner:GetPoint(1)), _G.UIParent)
    equal(#Mock.errors, 0)
    local _ = state
end)

scenario("the mouse over the second banner says what the first one says; the fade is its own", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.worn[TRINKET0] = FROZEN_HEART
        state.items[FROZEN_HEART] = { name = "Frozen Heart of the Mountain", equip = "INVTYPE_TRINKET" }
    end)
    Mock.slash("second on")
    local second = _G.AKForeverBiomesSecondBanner
    second:Enter()
    local tip = Mock.tip()
    equal(tip[1], "Winterspring")
    check(has(tip, "Snowy") and has(tip, "Boosted here") and has(tip, "Frozen Heart of the Mountain  worn"), table.concat(tip, " / "))
    check(has(tip, "Shift-drag to move"))
    equal(_G.AKForeverBiomesTip.__owner, second, "the tooltip stands by the banner the mouse is on")
    second:Leave()
    -- the words change: both banners fade in, each with an animation of its own
    local fade, firstFade = second.fadeIn, _G.AKForeverBiomesBanner.fadeIn
    check(fade and fade ~= firstFade)
    check(not fade.__playing, "shown for the first time: no fade")
    Mock.travel("Tanaris")
    check(fade.__playing and firstFade.__playing)
    -- the second banner alone (the first one switched off in an earlier session) fades just the same
    start({ db = { options = { minimap = false, second = true } } })
    equal(_G.AKForeverBiomesBanner, nil)
    check(not _G.AKForeverBiomesSecondBanner.fadeIn.__playing)
    Mock.travel("Tanaris")
    check(_G.AKForeverBiomesSecondBanner.fadeIn.__playing, "its own words are what it compares")
end)

scenario("the report says whether the second banner is on, its words and where it sits", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    Mock.slash("diag")
    local report = _G.AKForeverBiomesDB.report
    equal(report.display.second.on, false); equal(report.display.second.text, false)
    equal(report.display.second.place.home, "target")
    equal(report.display.place.home, "minimap")
    Mock.slash("second on")
    Mock.drag(_G.AKForeverBiomesSecondBanner, 300, 409, true)
    Mock.slash("diag")
    report = _G.AKForeverBiomesDB.report
    equal(report.display.second.on, true); equal(report.display.second.text, "Forest, Snowy, Mountain")
    equal(report.display.second.place.moved, true); equal(report.display.second.place.y, 400)
    equal(report.display.place.moved, false, "the first banner's place is its own")
    check(report.display.stats.second >= 1)
end)

------------------------------------------------------------------------
-- Which way a banner grows, and how many biomes it puts in a row
-- (the mock's letters are 6 wide: Forest 36, Snowy 30, Mountain 48, City 24; a diamond and its gaps 15;
-- the plate reaches 28 past the words on each side)
------------------------------------------------------------------------
-- where a name or a diamond of a banner is: the side of the banner it is counted from, x, y
local function at(piece)
    local _, _, from, x, y = piece:GetPoint(1)
    return from, x, y
end

scenario("'/biome grow right': the banner hangs by its left corner and its words start at its left edge, however long they get", function()
    start()
    local label = _G.AKForeverBiomesBanner
    equal((at(label.names[1])), "CENTER", "until asked otherwise: from the middle out")
    Mock.slash("grow right")
    check(printed("The banner now grows to the right: its left edge stays put."), table.concat(Mock.printed, " / "))
    local point, relative, relativePoint, x, y = label:GetPoint(1)
    equal(point, "TOPLEFT"); equal(relative, _G.Minimap); equal(relativePoint, "BOTTOMLEFT"); equal(x, 0); equal(y, -6)
    equal(#label.__points, 1)
    local from, left = at(label.names[1])
    equal(from, "LEFT"); equal(left, 28)
    equal(label:GetWidth(), 36 + 56)
    Mock.travel("Winterspring")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    equal(select(1, label:GetPoint(1)), "TOPLEFT", "the same corner")
    from, left = at(label.names[1])
    equal(from, "LEFT"); equal(left, 28, "the first name has not moved")
    equal(select(2, at(label.names[2])), 28 + 36 + 15); equal(select(2, at(label.names[3])), 28 + 36 + 15 + 30 + 15)
    equal(select(2, at(label.diamonds[1])), 28 + 36 + 5 + 2.5 + 0.5, "the diamond between the first two")
    equal((at(label.diamonds[1])), "LEFT")
    equal(label:GetWidth(), 144 + 56)
    equal(_G.AKForeverBiomesDB.options.grow, "right")
end)

scenario("'/biome grow left': the banner hangs by its right corner and its words end at its right edge", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    Mock.slash("grow left")
    check(printed("The banner now grows to the left: its right edge stays put."))
    local label = _G.AKForeverBiomesBanner
    local point, relative, relativePoint, x, y = label:GetPoint(1)
    equal(point, "TOPRIGHT"); equal(relative, _G.Minimap); equal(relativePoint, "BOTTOMRIGHT"); equal(x, 0); equal(y, -6)
    local from, left = at(label.names[3])
    equal(from, "RIGHT"); equal(left + 48, -28, "the last name ends where the plate starts to fade")
    equal(select(2, at(label.names[1])), -28 - 144)
    Mock.travel("Elwynn Forest")
    equal(select(2, at(label.names[1])) + 36, -28, "one name: it ends at the same spot")
    -- and back to the middle: as it was before
    Mock.slash("grow centre")
    check(printed("The banner now grows from its middle out to both sides."))
    equal(select(1, label:GetPoint(1)), "TOP"); equal(select(3, label:GetPoint(1)), "BOTTOM")
    from, left = at(label.names[1])
    equal(from, "CENTER"); equal(left, -18)
    equal(_G.AKForeverBiomesDB.options.grow, "middle")
end)

scenario("a banner that was dragged keeps the edge it grows away from: switching the way it grows does not make it jump", function()
    start()
    local label = _G.AKForeverBiomesBanner
    Mock.drag(label, 212, 309, true) -- 92 wide: its middle 300 left of the screen's, its left edge 346 left
    local saved = _G.AKForeverBiomesDB
    equal(saved.place.x, -300); equal(saved.place.grow, nil)
    Mock.slash("grow right")
    local point, relative, relativePoint, x, y = label:GetPoint(1)
    equal(point, "BOTTOMLEFT"); equal(relative, _G.UIParent); equal(relativePoint, "BOTTOM")
    equal(x, -346, "the left edge is where it was"); equal(y, 300)
    equal(saved.place.x, -346); equal(saved.place.grow, "right"); equal(saved.place.y, 300)
    Mock.travel("Winterspring") -- 200 wide now
    equal(select(1, label:GetPoint(1)), "BOTTOMLEFT"); equal(select(4, label:GetPoint(1)), -346, "longer words: the left edge stays")
    -- the other way: the right edge (346 left, 200 wide: 146 left of the middle) is what stays now
    Mock.slash("grow left")
    equal(select(1, label:GetPoint(1)), "BOTTOMRIGHT"); equal(select(4, label:GetPoint(1)), -146)
    equal(saved.place.x, -146); equal(saved.place.grow, "left")
    Mock.travel("Elwynn Forest")
    equal(select(4, label:GetPoint(1)), -146, "shorter words: the right edge stays")
    Mock.slash("grow middle")
    equal(select(1, label:GetPoint(1)), "BOTTOM"); equal(select(4, label:GetPoint(1)), -146 - 46)
    equal(saved.place.grow, nil)
    -- dropped while it grows to the right: the left edge is what is kept
    Mock.slash("grow right")
    Mock.travel("Winterspring")
    Mock.drag(label, 500, 409, true) -- 200 wide: its left edge at 400, 112 left of the screen's middle
    equal(saved.place.x, -112); equal(saved.place.y, 400); equal(saved.place.grow, "right")
    equal(select(1, label:GetPoint(1)), "BOTTOMLEFT"); equal(select(4, label:GetPoint(1)), -112)
    -- the next session
    start({ db = saved })
    label = _G.AKForeverBiomesBanner
    equal(select(1, label:GetPoint(1)), "BOTTOMLEFT"); equal(select(4, label:GetPoint(1)), -112); equal(select(5, label:GetPoint(1)), 400)
    equal((at(label.names[1])), "LEFT")
    equal(#Mock.errors, 0)
end)

scenario("'/biome rows 2': at most two biomes to a row, the rest on new rows underneath", function()
    start(nil, function(state) state.zone = "Winterspring"; state.sub = "Everlook" end)
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain, City")
    local label = _G.AKForeverBiomesBanner
    equal(label:GetHeight(), 18); equal(Mock.bannerArt().diamonds, 3)
    Mock.slash("rows 2")
    check(printed("The banner now shows at most 2 biomes to a row."), table.concat(Mock.printed, " / "))
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain, City", "the same names, in the same order")
    equal(label:GetHeight(), 18 + 14, "two rows")
    equal(label:GetWidth(), 87 + 56, "as wide as its widest row")
    equal(Mock.bannerArt().diamonds, 2, "a diamond between the two names of a row, none at a row's end")
    -- each row centred, the first one above the second
    local from, x, y = at(label.names[1])
    equal(from, "CENTER"); equal(x, -40); equal(y, 7)
    equal(select(3, at(label.names[2])), 7); equal(select(2, at(label.names[2])), -40 + 36 + 15)
    equal(select(2, at(label.names[3])), -43); equal(select(3, at(label.names[3])), -7)
    equal(select(3, at(label.names[4])), -7)
    equal(select(3, at(label.diamonds[1])), 7); equal(select(3, at(label.diamonds[2])), -7)
    -- hung under the minimap by its top: the new row reaches down, the first row stays
    equal(select(1, label:GetPoint(1)), "TOP"); equal(select(5, label:GetPoint(1)), -6)
    -- three biomes: two and one; one biome: one row again
    Mock.travel("Winterspring")
    equal(label:GetHeight(), 32); equal(Mock.bannerArt().diamonds, 1)
    equal(select(2, at(label.names[3])), -24); equal(select(3, at(label.names[3])), -7)
    equal(label:GetWidth(), 81 + 56, "the first row is the widest one here")
    Mock.travel("Elwynn Forest")
    equal(label:GetHeight(), 18); equal(Mock.bannerArt().diamonds, 0); equal(select(3, at(label.names[1])), 0)
    -- with a side that stays put, every row starts at that side
    Mock.slash("grow right")
    Mock.travel("Winterspring", "Everlook")
    equal(select(2, at(label.names[1])), 28); equal(select(2, at(label.names[3])), 28)
    Mock.slash("grow left")
    equal(select(2, at(label.names[2])) + 30, -28); equal(select(2, at(label.names[4])) + 24, -28)
    equal(_G.AKForeverBiomesDB.options.rows, 2)
end)

scenario("'/biome rows 1' makes the banner a list, one biome under the other; '/biome rows off' is one row again", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    local label = _G.AKForeverBiomesBanner
    Mock.slash("rows 1")
    check(printed("The banner now shows one biome to a row, as a list."))
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    equal(label:GetHeight(), 18 + 2 * 14); equal(label:GetWidth(), 48 + 56)
    equal(Mock.bannerArt().diamonds, 0)
    equal(select(3, at(label.names[1])), 14); equal(select(3, at(label.names[2])), 0); equal(select(3, at(label.names[3])), -14)
    equal(select(2, at(label.names[1])), -18); equal(select(2, at(label.names[3])), -24, "each centred")
    equal(Mock.bannerArt().pieces, 7, "one plate behind them all")
    Mock.travel("Somewhere") -- a place of no biome
    equal(Mock.bannerLine(), "No biome"); equal(label:GetHeight(), 18)
    Mock.travel("Winterspring")
    Mock.slash("rows off")
    check(printed("The banner now shows all its biomes in one row."))
    equal(label:GetHeight(), 18); equal(Mock.bannerArt().diamonds, 2); equal(label:GetWidth(), 144 + 56)
    equal(_G.AKForeverBiomesDB.options.rows, 0)
end)

scenario("a dragged banner of several rows keeps its top row where it was dropped: more rows reach down", function()
    start()
    local label = _G.AKForeverBiomesBanner
    Mock.drag(label, 212, 309, true)
    equal(select(5, label:GetPoint(1)), 300)
    Mock.slash("rows 1")
    equal(select(5, label:GetPoint(1)), 300, "one biome: one row, nothing changed")
    Mock.travel("Winterspring") -- three rows: 28 taller
    equal(select(1, label:GetPoint(1)), "BOTTOM")
    equal(select(5, label:GetPoint(1)), 300 - 28, "its bottom is lower, its top (318) is where it was")
    equal(_G.AKForeverBiomesDB.place.y, 300, "the saved place is the top row's")
    -- dropped while it has three rows: its middle at 409, 46 tall - the top row's bottom edge is at 414
    Mock.drag(label, 212, 409, true)
    equal(_G.AKForeverBiomesDB.place.y, 414)
    equal(select(5, label:GetPoint(1)), 386)
    Mock.slash("rows off")
    equal(select(5, label:GetPoint(1)), 414, "one row: at the top row's place")
    equal(#Mock.errors, 0)
end)

scenario("each banner has its own shape: 'second' in the command means the second banner", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    Mock.slash("second on")
    local first, second = _G.AKForeverBiomesBanner, _G.AKForeverBiomesSecondBanner
    Mock.slash("grow right second")
    check(printed("The second banner now grows to the right: its left edge stays put."), table.concat(Mock.printed, " / "))
    local point, relative, relativePoint, x, y = second:GetPoint(1)
    equal(point, "TOPLEFT"); equal(relative, _G.TargetFrame); equal(relativePoint, "BOTTOMLEFT"); equal(x, 0); equal(y, -4)
    equal((at(second.names[1])), "LEFT")
    equal(select(1, first:GetPoint(1)), "TOP", "the first banner is as it was"); equal((at(first.names[1])), "CENTER")
    Mock.slash("rows second 1") -- (the words in either order)
    check(printed("The second banner now shows one biome to a row, as a list."))
    equal(second:GetHeight(), 46); equal(first:GetHeight(), 18)
    Mock.slash("rows 2")
    equal(first:GetHeight(), 32); equal(second:GetHeight(), 46)
    local saved = _G.AKForeverBiomesDB
    equal(saved.options.grow2, "right"); equal(saved.options.rows2, 1); equal(saved.options.rows, 2); equal(saved.options.grow, nil)
    -- a dragged second banner keeps its own edge
    Mock.drag(second, 300, 409, true) -- 104 wide, 46 tall
    equal(saved.place2.x, 300 - 512 - 52); equal(saved.place2.grow, "right"); equal(saved.place2.y, 386 + 28)
    equal(saved.place, nil)
    -- a screen without the target frame: hung under the top of the screen by the same corner
    start({ noTargetFrame = true, db = { options = { second = true, grow2 = "left" } } })
    point, relative, relativePoint = _G.AKForeverBiomesSecondBanner:GetPoint(1)
    equal(point, "TOPRIGHT"); equal(relative, _G.UIParent); equal(relativePoint, "TOP")
    -- the next session keeps both shapes
    start({ db = saved })
    equal(_G.AKForeverBiomesSecondBanner:GetHeight(), 18, "Elwynn Forest: one biome")
    Mock.travel("Winterspring")
    equal(_G.AKForeverBiomesSecondBanner:GetHeight(), 46); equal(_G.AKForeverBiomesBanner:GetHeight(), 32)
    equal(select(1, _G.AKForeverBiomesSecondBanner:GetPoint(1)), "BOTTOMLEFT")
    equal(#Mock.errors, 0)
end)

scenario("the bare commands say how each banner is shaped and what can be asked; a word that is no choice changes nothing", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    Mock.slash("grow right second"); Mock.slash("rows 3")
    Mock.printed = {}
    Mock.slash("grow")
    check(printed("The banner grows from its middle out to both sides."), table.concat(Mock.printed, " / "))
    check(printed("The second banner grows to the right: its left edge stays put."))
    check(printed("'/biome grow middle', '/biome grow right' or '/biome grow left'; add 'second' for the second banner."))
    Mock.printed = {}
    Mock.slash("rows")
    check(printed("The banner shows at most 3 biomes to a row."), table.concat(Mock.printed, " / "))
    check(printed("The second banner shows all its biomes in one row."))
    check(printed("'/biome rows 1' to '/biome rows 9', or '/biome rows off' for one row"))
    local options = _G.AKForeverBiomesDB.options
    for _, text in ipairs({ "grow up", "grow right left", "grow second", "rows 12", "rows -1", "rows 1.5", "rows two", "rows 2 3", "rows second" }) do
        Mock.printed = {}
        Mock.slash(text)
        check(not printed(" now "), "'" .. text .. "' is no choice: " .. table.concat(Mock.printed, " / "))
        equal(options.grow, nil); equal(options.grow2, "right"); equal(options.rows, 3); equal(options.rows2, nil)
    end
    Mock.slash("help")
    check(printed("/biome grow") and printed("/biome rows"), "both are in the list of commands")
    -- a shape that is no shape (a file edited by hand) is the default one
    local saved = _G.AKForeverBiomesDB
    saved.options.grow, saved.options.rows, saved.options.grow2, saved.options.rows2 = "up", 2.5, true, "many"
    saved.options.second = true
    start({ db = saved }, function(state) state.zone = "Winterspring" end)
    equal(_G.AKForeverBiomesBanner:GetHeight(), 18); equal((at(_G.AKForeverBiomesBanner.names[1])), "CENTER")
    equal(select(1, _G.AKForeverBiomesSecondBanner:GetPoint(1)), "TOP")
    Mock.printed = {}
    Mock.slash("grow"); Mock.slash("rows")
    check(printed("The banner grows from its middle out to both sides.") and printed("The second banner grows from its middle out to both sides."),
        table.concat(Mock.printed, " / "))
    check(printed("The banner shows all its biomes in one row.") and printed("The second banner shows all its biomes in one row."))
    Mock.slash("diag")
    equal(_G.AKForeverBiomesDB.report.display.shape.grow, "middle"); equal(_G.AKForeverBiomesDB.report.display.second.shape.rows, 0)
    equal(#Mock.errors, 0)
end)

scenario("the report says how each banner is shaped and how many rows it drew", function()
    start(nil, function(state) state.zone = "Winterspring" end)
    Mock.slash("diag")
    local report = _G.AKForeverBiomesDB.report
    equal(report.display.shape.grow, "middle"); equal(report.display.shape.rows, 0); equal(report.display.shape.drawn, 1)
    equal(report.display.second.shape.grow, "middle"); equal(report.display.second.shape.drawn, 0, "not on screen")
    Mock.slash("second on"); Mock.slash("grow left second"); Mock.slash("rows 2")
    Mock.drag(_G.AKForeverBiomesSecondBanner, 300, 409, true)
    Mock.slash("diag")
    report = _G.AKForeverBiomesDB.report
    equal(report.display.shape.rows, 2); equal(report.display.shape.drawn, 2)
    equal(report.display.second.shape.grow, "left"); equal(report.display.second.shape.drawn, 1)
    equal(report.display.second.place.grow, "left", "which edge the saved place is")
    equal(report.options.grow2, "left"); equal(report.options.rows, 2)
end)

scenario("the mouse over the line: the biomes by their full names, and what you carry that counts here", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.worn[TRINKET0] = FROZEN_HEART
        state.bags[0][3] = UTHERS
        state.items[FROZEN_HEART] = { name = "Frozen Heart of the Mountain", equip = "INVTYPE_TRINKET" }
        state.items[UTHERS] = { name = "Uther's Strength", equip = "INVTYPE_TRINKET" }
    end)
    _G.AKForeverBiomesBanner:Enter()
    local tip = Mock.tip()
    equal(tip[1], "Winterspring")
    check(has(tip, "Forest and Grassland") and has(tip, "Snowy") and has(tip, "Mountainous"))
    check(has(tip, "Boosted here") and has(tip, "Frozen Heart of the Mountain  worn"), table.concat(tip, " / "))
    check(not has(tip, "Not boosted") and not has(tip, "Uther's Strength"), "gear that does not count here is not listed: " .. table.concat(tip, " / "))
    equal(_G.AKForeverBiomesTip.__owner, _G.AKForeverBiomesBanner, "a tooltip of our own, not Blizzard's")
    equal(_G.AKForeverBiomesTip.__anchor, "ANCHOR_BOTTOMLEFT", "under a banner that sits under the minimap, towards the screen")
    check(has(tip, "Shift-drag to move"), "the hover says how to move it")
    -- moved into the lower half of the screen, the tooltip stands above it
    Mock.drag(_G.AKForeverBiomesBanner, 512, 100, true)
    _G.AKForeverBiomesBanner:Enter()
    equal(_G.AKForeverBiomesTip.__anchor, "ANCHOR_TOP")
end)

------------------------------------------------------------------------
-- The look of the line: the banner
------------------------------------------------------------------------
local function near(a, b)
    return math.abs(a - b) < 0.001
end

scenario("the banner: each biome's name in its own colour, a gold diamond between two, a plate that fades out", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
    end)
    local label = _G.AKForeverBiomesBanner
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    for index, key in ipairs({ "forest", "snowy", "mountain" }) do
        local want, got = ns.Where.COLORS[key], label.names[index].__textColor
        check(near(got[1], want[1]) and near(got[2], want[2]) and near(got[3], want[3]), key .. " is not in its own colour")
    end
    local art = Mock.bannerArt()
    equal(art.diamonds, 2, "one diamond between each two names")
    check(near(label.diamonds[1].__rotation, math.pi / 4), "a square turned on its corner")
    equal(art.pieces, 7, "a plate, its two fading ends and two hairlines of two halves")
    equal(art.fading, 6)
    local plate = label.banner[1].__color
    check(plate[1] == 0 and plate[4] > 0 and plate[4] <= 0.3, "a faint tint behind the words, not a dark shadow: " .. tostring(plate[4]))
    -- the names sit side by side, left to right, centred on the label, and the label is wider than them
    local left = {}
    for index = 1, 3 do
        local point, relative, relativePoint, x = label.names[index]:GetPoint(1)
        equal(point, "LEFT"); equal(relative, label); equal(relativePoint, "CENTER")
        left[index] = x
    end
    check(left[1] < 0 and left[1] < left[2] and left[2] < left[3], "left to right")
    local last = left[3] + label.names[3]:GetStringWidth()
    check(math.abs(last + left[1]) <= 1, "centred: " .. left[1] .. " .. " .. last)
    check(left[2] >= left[1] + label.names[1]:GetStringWidth() + 10, "room for the diamond")
    check(label:GetWidth() >= (last - left[1]) + 40, "the plate reaches past the names before it fades")
    -- a zone of one biome: one name, no diamond; the spare names and diamonds are off screen
    Mock.travel("Elwynn Forest")
    equal(Mock.bannerLine(), "Forest")
    equal(Mock.bannerArt().diamonds, 0)
    check(label:GetWidth() < 150, "the label shrinks with its words")
end)

scenario("crossing into another biome fades the line in; the same biomes again, or a switch flipped, do not", function()
    start()
    local fade = _G.AKForeverBiomesBanner.fadeIn
    equal(fade.__plays or 0, 0, "nothing fades at login")
    Mock.travel("Winterspring")
    equal(fade.__plays, 1)
    Mock.travel("Winterspring", "Frostfire Hot Springs", nil, "ZONE_CHANGED")
    equal(fade.__plays, 1, "the same biomes")
    Mock.slash("minimap off"); Mock.slash("minimap on")
    equal(fade.__plays, 1, "a switch is no crossing")
    Mock.travel("Winterspring", "Everlook", nil, "ZONE_CHANGED")
    equal(fade.__plays, 2)
    equal(#Mock.timers, 0, "an animation of the label's own: no timer")
end)

scenario("the banner is the one look: 'style' is no command, and a choice saved by an older build is left alone", function()
    start(nil, function(state)
        state.zone = "Winterspring"
    end)
    Mock.slash("style medallions")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    equal(_G.AKForeverBiomesDB.options.style, nil, "nothing was saved")
    equal(Mock.ns.OPTION_DEFAULTS.style, nil, "there is no such setting")
    local saved = _G.AKForeverBiomesDB
    saved.options.style = "medallions"
    start({ db = saved }, function(state)
        state.zone = "Winterspring"
    end)
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    equal(Mock.bannerArt().pieces, 7)
    equal(#Mock.errors, 0)
end)

scenario("the banner in a place of no biome: the grey words; the names come back when you walk into one", function()
    start(nil, function(state)
        state.zone = "The Great Sea"
    end)
    equal(Mock.bannerLine(), "No biome")
    Mock.travel("Winterspring")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    Mock.travel("The Great Sea")
    equal(Mock.bannerLine(), "No biome")
    equal(Mock.bannerArt().diamonds, 0)
end)

scenario("a client without colour objects or animations still draws the banner, plainly", function()
    start({ noColor = true, noAnimations = true }, function(state)
        state.zone = "Winterspring"
    end)
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain")
    local art = Mock.bannerArt()
    equal(art.fading, 0, "nothing can fade")
    equal(art.pieces, 3, "one plate and two hairlines, edge to edge")
    equal(_G.AKForeverBiomesBanner.fadeIn, nil)
    Mock.travel("Tanaris")
    equal(Mock.bannerLine(), "Wasteland, Desert")
    equal(#Mock.errors, 0)
end)

scenario("'/biome motion off' stills everything: no glow, no fade; 'on' brings them back", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
    end)
    Mock.openBags()
    equal(Mock.glows("bags"), "0:1")
    Mock.slash("motion off")
    check(printed("off"))
    equal(_G.AKForeverBiomesDB.options.motion, false, "saved")
    equal(Mock.glows("bags"), ""); equal(Mock.borders("bags"), "0:1", "the border stays, still")
    equal(Mock.glowCount(), 0, "not one light is left on")
    equal(ns.Marks.Glowing("bags").playing, 0)
    local fade = _G.AKForeverBiomesBanner.fadeIn
    local plays = fade.__plays or 0
    Mock.travel("Tanaris"); Mock.travel("Winterspring")
    equal(fade.__plays or 0, plays, "no fade")
    Mock.slash("motion on")
    equal(Mock.glows("bags"), "0:1"); equal(ns.Marks.Glowing("bags").playing, 1)
    Mock.travel("Tanaris"); Mock.travel("Winterspring")
    equal(fade.__plays or 0, plays + 2, "and the line fades in again")
end)

------------------------------------------------------------------------
-- The world map
------------------------------------------------------------------------
local function maps(state)
    state.maps[947] = { name = "Azeroth", parentMapID = 0, mapType = 1 }
    state.maps[1414] = { name = "Kalimdor", parentMapID = 947, mapType = 2 }
    state.maps[1415] = { name = "Eastern Kingdoms", parentMapID = 947, mapType = 2 }
    state.maps[1452] = { name = "Winterspring", parentMapID = 1414, mapType = 3 }
    state.maps[1436] = { name = "Westfall", parentMapID = 1415, mapType = 3 }
    state.maps[1437] = { name = "Jangolode Mine", parentMapID = 1436, mapType = 5 }
    state.maps[1446] = { name = "Tanaris", parentMapID = 1414, mapType = 3 }
    state.maps[291] = { name = "The Deadmines", parentMapID = 1436, mapType = 4 }
    state.maps[1434] = { name = "Stranglethorn Vale", parentMapID = 1415, mapType = 3 }
end

scenario("the world map names the biomes of the zone it shows, and the towns inside that add one", function()
    start(nil, maps)
    equal(Mock.mapLine(), nil, "nothing is made for a map that was never opened")
    equal(_G.AKForeverBiomesMapLabel, nil)
    Mock.showMap(1452)
    equal(Mock.mapLine(), "Winterspring: Forest and Grassland, Snowy, Mountainous\nEverlook: Strongholds and Cities")
    Mock.showMap(1446)
    equal(Mock.mapLine(), "Tanaris: Wasteland, Desert\nGadgetzan: Strongholds and Cities")
    Mock.showMap(291)
    equal(Mock.mapLine(), "The Deadmines: Cavernous or Underground, Strongholds and Cities")
    -- a town is listed with what it ADDS, not with the zone's biomes over again
    Mock.showMap(1434)
    equal(Mock.mapLine(), "Stranglethorn Vale: Forest and Grassland, Mountainous\nBooty Bay: Strongholds and Cities")
    equal(_G.AKForeverBiomesMapLabel.__parent, _G.WorldMapFrame)
end)

scenario("in the full-screen map the label sits at the bottom of the map, clear of the area name at the top", function()
    start(nil, maps)
    Mock.showMap(1452)
    Mock.sizeMap(true)
    local label = _G.AKForeverBiomesMapLabel
    equal(#label.__points, 1)
    local point, on, onPoint, x, y = label:GetPoint(1)
    equal(point, "BOTTOM"); equal(on, _G.WorldMapFrame.ScrollContainer); equal(onPoint, "BOTTOM")
    equal(x, 0)
    check(y > 0 and y <= 12, "just above the map's bottom edge: " .. tostring(y))
    -- two lines of words grow upwards from there, and the words stay inside the plate
    local textPoint, textOn = label.text:GetPoint(1)
    equal(textPoint, "BOTTOM"); equal(textOn, label)
    Mock.showMap(1437) -- one line: the same place
    equal(#label.__points, 1)
    equal(select(5, label:GetPoint(1)), y)
    Mock.slash("diag")
    equal(_G.AKForeverBiomesDB.report.display.mapPlace, "inside", "kept for the report")
end)

scenario("in the small map window the label hangs under the window, off the map and the game's coordinates", function()
    start(nil, maps)
    Mock.showMap(1452) -- a map opens small
    local label = _G.AKForeverBiomesMapLabel
    equal(#label.__points, 1)
    local point, on, onPoint, x, y = label:GetPoint(1)
    equal(point, "TOP"); equal(on, _G.WorldMapFrame.ScrollContainer); equal(onPoint, "BOTTOM")
    equal(x, 0)
    check(y <= -6 and y >= -16, "just under the window's bottom border: " .. tostring(y))
    equal(Mock.mapLine(), "Winterspring: Forest and Grassland, Snowy, Mountainous\nEverlook: Strongholds and Cities")
    equal(label.__parent, _G.WorldMapFrame, "still the map's own child: it closes with the map")
    Mock.slash("diag")
    equal(_G.AKForeverBiomesDB.report.display.mapPlace, "under", "kept for the report")
end)

scenario("the label follows the map being made full-screen and small again", function()
    start(nil, maps)
    Mock.showMap(1452)
    local label = _G.AKForeverBiomesMapLabel
    local function at()
        equal(#label.__points, 1, "one anchor at a time")
        local point, _, onPoint = label:GetPoint(1)
        return point .. ">" .. onPoint
    end
    equal(at(), "TOP>BOTTOM")
    Mock.sizeMap(true)
    equal(at(), "BOTTOM>BOTTOM")
    equal(Mock.mapLine(), "Winterspring: Forest and Grassland, Snowy, Mountainous\nEverlook: Strongholds and Cities")
    Mock.sizeMap(false)
    equal(at(), "TOP>BOTTOM")
    Mock.showMap(1437)
    equal(at(), "TOP>BOTTOM")
    equal(Mock.mapLine(), "Westfall: Forest and Grassland, Wasteland")
    -- a map made full-screen while it shows a continent: the label is in place when a zone is next shown
    Mock.showMap(1414)
    Mock.sizeMap(true)
    Mock.showMap(1452)
    equal(at(), "BOTTOM>BOTTOM")
end)

scenario("a map that cannot say which view it is in keeps the label inside the map, where it can be seen", function()
    start(nil, maps)
    Mock.asBlizzard(function() _G.WorldMapFrame.IsMaximized = nil end)
    Mock.showMap(1452)
    local label = _G.AKForeverBiomesMapLabel
    local point, _, onPoint = label:GetPoint(1)
    equal(point, "BOTTOM"); equal(onPoint, "BOTTOM")
    -- nor does a map whose answer fails move it, or raise an error
    Mock.asBlizzard(function() _G.WorldMapFrame.IsMaximized = function() error("no view") end end)
    Mock.showMap(1437)
    point, _, onPoint = label:GetPoint(1)
    equal(point, "BOTTOM"); equal(onPoint, "BOTTOM")
    equal(Mock.mapLine(), "Westfall: Forest and Grassland, Wasteland")
    equal(#Mock.errors, 0)
end)

scenario("the plate behind the map label is a faint tint, not a dark box", function()
    start(nil, maps)
    Mock.showMap(1452)
    local plate = _G.AKForeverBiomesMapLabel.plate.__color
    check(plate[1] == 0 and plate[4] > 0 and plate[4] <= 0.35, "a tint behind the words: " .. tostring(plate[4]))
end)

scenario("a world map without the part the map is drawn in gets the label on its own bottom edge", function()
    start(nil, maps)
    Mock.asBlizzard(function() _G.WorldMapFrame.ScrollContainer = nil end)
    Mock.showMap(1452)
    local point, on, onPoint = _G.AKForeverBiomesMapLabel:GetPoint(1)
    equal(point, "TOP"); equal(on, _G.WorldMapFrame); equal(onPoint, "BOTTOM")
    Mock.sizeMap(true)
    point, on, onPoint = _G.AKForeverBiomesMapLabel:GetPoint(1)
    equal(point, "BOTTOM"); equal(on, _G.WorldMapFrame); equal(onPoint, "BOTTOM")
    equal(Mock.mapLine(), "Winterspring: Forest and Grassland, Snowy, Mountainous\nEverlook: Strongholds and Cities")
end)

scenario("a continent has no biome to name; a cave's map is read as the zone it lies in", function()
    start(nil, maps)
    Mock.showMap(1414)
    equal(Mock.mapLine(), nil)
    Mock.showMap(1437)
    equal(Mock.mapLine(), "Westfall: Forest and Grassland, Wasteland")
    Mock.showMap(947)
    equal(Mock.mapLine(), nil)
    Mock.showMap(4242) -- a map the client knows nothing of
    equal(Mock.mapLine(), nil)
end)

scenario("the map label follows the map being closed and opened again, and '/biome map off'", function()
    start(nil, maps)
    Mock.showMap(1452)
    Mock.asBlizzard(function() _G.WorldMapFrame:Hide() end)
    equal(Mock.mapLine(), nil)
    Mock.showMap(1436)
    equal(Mock.mapLine(), "Westfall: Forest and Grassland, Wasteland")
    Mock.slash("map off")
    equal(Mock.mapLine(), nil)
    Mock.showMap(1452)
    equal(Mock.mapLine(), nil)
    Mock.slash("map on")
    equal(Mock.mapLine(), "Winterspring: Forest and Grassland, Snowy, Mountainous\nEverlook: Strongholds and Cities")
end)

------------------------------------------------------------------------
-- Gear
------------------------------------------------------------------------
scenario("biome gear counts in its biome and nowhere else", function()
    local ns = start()
    check(not ns.Gear:IsActive(FROZEN_HEART), "Elwynn Forest is not Snowy")
    Mock.travel("Winterspring")
    check(ns.Gear:IsActive(FROZEN_HEART))
    check(not ns.Gear:IsActive(UTHERS))
    Mock.travel("Eastern Plaguelands")
    check(ns.Gear:IsActive(UTHERS), "Wasteland or Haunted: either is enough")
    equal(ns.Gear:State(6948), nil, "a hearthstone has nothing to do with the place")
end)

scenario("zone gear counts in its named zones, a dungeon among them", function()
    local ns = start()
    check(ns.Gear:IsActive(STAFF_OF_WESTFALL), "Elwynn Forest is on its list")
    Mock.travel("Duskwood")
    check(not ns.Gear:IsActive(STAFF_OF_WESTFALL))
    Mock.travel("The Deadmines", "", { instance = 36 })
    check(ns.Gear:IsActive(STAFF_OF_WESTFALL))
end)

scenario("a set bonus counts once enough pieces are worn, in the right place", function()
    local ns = start(nil, function(state)
        state.zone = "Eastern Plaguelands"
        state.worn[CHEST] = RIDER[1]
    end)
    local state = ns.Gear:State(RIDER[1])
    check(not state.active)
    equal((ns.Gear.Describe(state.parts[1])), "Set bonus (2 pieces): this place counts - 1 of 2 worn")
    Mock.wear(LEGS, RIDER[2])
    check(ns.Gear:IsActive(RIDER[1]) and ns.Gear:IsActive(RIDER[3]), "every piece of the set is marked")
    equal((ns.Gear.Describe(ns.Gear:State(RIDER[1]).parts[1])), "Set bonus (2 pieces) active here")
    Mock.travel("Elwynn Forest")
    check(not ns.Gear:IsActive(RIDER[1]))
    equal((ns.Gear.Describe(ns.Gear:State(RIDER[1]).parts[1])), "Set bonus (2 pieces): not here")
    Mock.travel("Eastern Plaguelands")
    Mock.wear(LEGS, nil)
    check(not ns.Gear:IsActive(RIDER[1]), "a piece taken off: the bonus is gone")
end)

scenario("gear the tables do not know is read from its tooltip, once", function()
    local ns, state = start(nil, function(state)
        state.zone = "Redridge Mountains"
        state.items[900001] = { name = "Crag Band", equip = "INVTYPE_FINGER", lines = { "Equip: Strength increased by 6 in Mountainous areas." } }
        state.items[900002] = { name = "Plain Band", equip = "INVTYPE_FINGER", lines = { "+5 Stamina" } }
        state.items[900003] = { name = "Marsh Lily", equip = "", lines = { "Use: Restores health in Swamp areas." } }
        state.items[900004] = { name = "Gate Charm", equip = "INVTYPE_NECK", lines = { "Equip: Healing increased by 11. This effect is doubled in Strongholds and Cities." } }
        state.items[900005] = { name = "Bog Idol", equip = "INVTYPE_TRINKET", lines = { "Equip: Improves your chance to get a critical strike by 1.0%. This effect is doubled in Marsh and Swamp areas." } }
    end)
    check(ns.Gear:IsActive(900001), "Redridge Mountains are Mountainous")
    check(ns.Gear:IsActive(900001))
    equal(state.asked.itemByID, 1, "its tooltip is asked for once")
    equal(ns.Gear:State(900002), nil)
    equal(ns.Gear:State(900002), nil)
    equal(state.asked.itemByID, 2)
    equal(ns.Gear:State(900003), nil, "not gear: never read")
    equal(state.asked.itemByID, 2)
    equal(table.concat(ns.Gear:State(900004).parts[1].where, ","), "city")
    equal(table.concat(ns.Gear:State(900005).parts[1].where, ","), "swamp", "the sentence with the biome, past a decimal point")
    equal(ns.Gear:State(900001).parts[1].source, "tooltip")
end)

scenario("words that only sound like a biome are not one", function()
    local ns = start(nil, function(state)
        state.items[900010] = { name = "Angler's Hat", equip = "INVTYPE_HEAD", lines = { "Equip: Increases your chance of fishing successfully in higher level areas." } }
        state.items[900011] = { name = "Desert Winds", equip = "INVTYPE_TRINKET", lines = { "Use: Slows nearby enemies. Found in the Forest of Tanaris." } }
        state.items[900012] = { name = "Dream Flask", equip = "INVTYPE_TRINKET", lines = { "This has no effect outside of areas under the influence of the Nightmare." } }
        state.items[900013] = { name = "City Guard's Ring", equip = "INVTYPE_FINGER", lines = { "Equip: +10 Stamina.", "\"Worn by the guards of Stormwind City.\"" } }
    end)
    for item = 900010, 900013 do
        equal(ns.Gear:State(item), nil, "item " .. item)
    end
end)

scenario("an item still loading is asked again later instead of being written off", function()
    local ns, state = start(nil, function(state)
        state.zone = "Winterspring"
        state.items[900020] = { name = "Retrieving item information", equip = "INVTYPE_TRINKET", lines = {} }
    end)
    equal(ns.Gear:State(900020), nil)
    state.items[900020] = { name = "Rime Token", equip = "INVTYPE_TRINKET", lines = { "Equip: Movement speed increased by 3% in Snowy areas." } }
    check(ns.Gear:IsActive(900020))
end)

scenario("a set bonus read from a tooltip counts only while the game shows it as yours", function()
    local grey, green = { 0.5, 0.5, 0.5 }, { 0, 1, 0 }
    local ns, state = start(nil, function(state)
        state.zone = "Winterspring"
        state.items[900030] = { name = "Frostbound Hood", equip = "INVTYPE_HEAD",
            lines = { { "(2) Set: Increases damage by 10 in Snowy areas.", grey[1], grey[2], grey[3] } } }
    end)
    equal(ns.Gear:State(900030), nil, "the bonus is greyed out: not yours")
    state.items[900030].lines = { { "(2) Set: Increases damage by 10 in Snowy areas.", green[1], green[2], green[3] } }
    check(ns.Gear:IsActive(900030), "asked again, not remembered: it changes with what is worn")
end)

------------------------------------------------------------------------
-- Borders
------------------------------------------------------------------------
scenario("the bag window: a border on the boosted item's slot, gone when you leave the biome", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][3] = FROZEN_HEART
        state.bags[0][5] = UTHERS
    end)
    equal(Mock.borders("bags"), "", "closed bags: nothing drawn")
    Mock.openBags()
    equal(Mock.borders("bags"), "0:3")
    Mock.travel("Eastern Plaguelands")
    equal(Mock.borders("bags"), "0:5")
    Mock.travel("Elwynn Forest")
    equal(Mock.borders("bags"), "")
end)

scenario("the bag borders follow the bags' contents, and the window being closed and opened", function()
    start(nil, function(state)
        state.zone = "Winterspring"
    end)
    Mock.openBags()
    equal(Mock.borders("bags"), "")
    Mock.carry(0, 7, FROZEN_HEART)
    equal(Mock.borders("bags"), "0:7")
    Mock.carry(0, 7, nil)
    Mock.carry(0, 2, FROZEN_HEART)
    equal(Mock.borders("bags"), "0:2")
    Mock.closeBags()
    equal(Mock.borders("bags"), "")
    Mock.openBags() -- Blizzard hands out fresh buttons at every opening
    equal(Mock.borders("bags"), "0:2")
    Mock.slash("bags off")
    equal(Mock.borders("bags"), "")
    Mock.slash("bags on")
    equal(Mock.borders("bags"), "0:2")
end)

scenario("with nothing boosted in the bags not one of Blizzard's bag frames is asked anything", function()
    start(nil, function(state)
        state.bags[0][3] = FROZEN_HEART -- Snowy gear, in Elwynn Forest
    end)
    Mock.openBags()
    local before = Mock.reads
    Mock.fire("BAG_UPDATE_DELAYED")
    Mock.fire("BAG_UPDATE_DELAYED")
    _G.UpdateContainerFrameAnchors()
    equal(Mock.reads - before, 0)
end)

scenario("the character sheet: a border on worn gear whose bonus is on, following what is worn", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.worn[TRINKET0] = FROZEN_HEART
        state.worn[TRINKET1] = UTHERS
        state.worn[MAINHAND] = STAFF_OF_WESTFALL
    end)
    Mock.openCharacter()
    equal(Mock.borders("character"), "CharacterTrinket0Slot")
    Mock.travel("Westfall")
    equal(Mock.borders("character"), "CharacterMainHandSlot CharacterTrinket1Slot")
    Mock.wear(TRINKET1, nil)
    equal(Mock.borders("character"), "CharacterMainHandSlot")
    Mock.slash("character off")
    equal(Mock.borders("character"), "")
end)

scenario("the bank: borders on the tab it shows, redone when another tab is clicked", function()
    start(nil, function(state)
        state.zone = "Winterspring"
    end)
    Mock.openBank(6, { [2] = FROZEN_HEART, [9] = UTHERS })
    Mock.advance(0)
    equal(Mock.borders("bank"), "tab 6:2")
    Mock.bankTab(7, { [4] = FROZEN_HEART })
    equal(Mock.borders("bank"), "tab 7:4")
    Mock.travel("Elwynn Forest")
    equal(Mock.borders("bank"), "")
    Mock.travel("Winterspring")
    Mock.slash("bank off")
    equal(Mock.borders("bank"), "")
end)

scenario("always smooth: no timer runs on its own, and a click with the bank closed starts none", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
    end)
    Mock.openBags()
    Mock.travel("Tanaris")
    Mock.fire("GLOBAL_MOUSE_UP", "LeftButton")
    Mock.fire("BAG_UPDATE_DELAYED")
    equal(#Mock.timers, 0)
end)

------------------------------------------------------------------------
-- The glow on boosted gear
------------------------------------------------------------------------
scenario("boosted gear glows: a steady border and three lights breathing over it, one animation per window", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
        state.bags[0][3] = 900070
        state.bags[0][4] = UTHERS
        state.items[900070] = { name = "Rimefang Loop", equip = "INVTYPE_FINGER", lines = { "Equip: +1 in Snowy areas." } }
    end)
    Mock.openBags()
    equal(Mock.borders("bags"), "0:1 0:3")
    local words, lights = Mock.glows("bags")
    equal(words, "0:1 0:3", "every bordered slot glows, and no other")
    equal(#lights[1], 3, "a wash, the bag glow and a halo")
    local wash, glow, halo
    for _, light in ipairs(lights[1]) do
        if light.__atlas then glow = light elseif light.__texture then halo = light else wash = light end
        check(light.__parent ~= light.__points[1][2], "a texture of our own frame, not of Blizzard's button")
    end
    equal(glow.__atlas, "bags-glow-white", "the game's own bag glow")
    equal(halo.__texture, "Interface\\Buttons\\UI-ActionButton-Border", "the game's own soft frame")
    for _, light in ipairs({ glow, halo }) do
        local tint = light.__vertex
        check(tint[2] == 1.0 and tint[1] < 0.5 and tint[4] == 1, "in the border's green, at full strength")
    end
    check(wash.__color[2] == 1.0 and wash.__color[4] >= 0.2 and wash.__color[4] <= 0.4, "a green light over the icon")
    -- where they lie: the wash inside the border, the bag glow on the slot, the halo well past its edge
    local function reach(light)
        return -light.__points[1][4] -- TOPLEFT's x: how far left of the slot's corner
    end
    check(reach(wash) < 0, "the wash stays inside the border")
    equal(reach(glow), 0)
    check(reach(halo) >= 10, "the halo reaches past the slot")
    equal(ns.Marks.stats.halo, true)
    local textures = { glow }
    local glowing = ns.Marks.Glowing("bags")
    equal(glowing.pulses, 1, "one animation for the window, however many slots glow")
    equal(glowing.playing, 1)
    equal(glowing.groups[1].__looping, "BOUNCE", "it swells and ebbs")
    -- the borders are not on the frame that breathes: they stay steady
    local border
    for _, frame in ipairs(Mock.frames) do
        if frame.__kind == "Texture" and frame.__blend ~= "ADD" and frame.__points[1] and frame.__points[1][2] == textures[1].__points[1][2] then
            border = frame
        end
    end
    check(border and border.__parent ~= textures[1].__parent, "border and glow on different frames")
    -- leaving the biome: nothing glows and the animation rests
    Mock.travel("Tanaris")
    equal(Mock.glows("bags"), "0:4", "now the Wasteland gear glows")
    equal(Mock.glowCount(), 3, "and the slot that lost its border lost its lights")
    Mock.travel("Elwynn Forest")
    equal(Mock.glows("bags"), ""); equal(ns.Marks.Glowing("bags").playing, 0, "nothing to light: it rests")
    equal(Mock.glowCount(), 0)
    -- back, then the bags closed and opened again: it breathes again
    Mock.travel("Winterspring")
    equal(ns.Marks.Glowing("bags").playing, 1)
    Mock.closeBags()
    equal(ns.Marks.Glowing("bags").playing, 0)
    Mock.openBags()
    equal(Mock.glows("bags"), "0:1 0:3"); equal(ns.Marks.Glowing("bags").playing, 1)
    equal(#Mock.timers, 0, "an animation, not a timer")
end)

scenario("the character sheet and the bank glow too; a window shown again starts its glow again by itself", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
        state.worn[TRINKET0] = FROZEN_HEART
    end)
    Mock.openCharacter()
    equal(Mock.glows("character"), "CharacterTrinket0Slot")
    equal(ns.Marks.Glowing("character").playing, 1)
    Mock.closeCharacter()
    equal(ns.Marks.Glowing("character").playing, 0, "(the client stops what is hidden)")
    Mock.openCharacter() -- no event of the game's tells the addon: the glow's own frame notices
    equal(ns.Marks.Glowing("character").playing, 1)
    Mock.openBank(6, { [2] = FROZEN_HEART })
    Mock.advance(0)
    equal(Mock.glows("bank"), "tab 6:2")
    equal(ns.Marks.Glowing("bank").playing, 1)
end)

scenario("a client without the bag glow or the halo's file is lit by what it has; without animations, a still glow", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
        state.missingAtlas["bags-glow-white"] = true
    end)
    Mock.openBags()
    local words, lights = Mock.glows("bags")
    equal(words, "0:1")
    equal(#lights[1], 2, "the wash and the halo")
    check(not lights[1][1].__atlas and not lights[1][2].__atlas)
    equal(ns.Marks.stats.glowArt, "wash"); equal(ns.Marks.stats.halo, true)
    equal(ns.Marks.Glowing("bags").playing, 1)
    -- the halo's file is not in this client: it is not drawn (a missing file would show as a square)
    ns = start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
        state.missingFiles["ui-actionbutton-border"] = true
    end)
    Mock.openBags()
    words, lights = Mock.glows("bags")
    equal(#lights[1], 2, "the wash and the bag glow")
    check(not lights[1][1].__texture and not lights[1][2].__texture)
    equal(ns.Marks.stats.glowArt, "atlas"); equal(ns.Marks.stats.halo, false)
    -- a client that cannot be asked about files gets no halo either; one that keeps the answer secret, neither
    ns = start({ noFileLookup = true, noAtlas = true, noAnimations = true }, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
    end)
    Mock.openBags()
    words, lights = Mock.glows("bags")
    equal(words, "0:1"); equal(Mock.borders("bags"), "0:1")
    equal(#lights[1], 1, "the wash alone")
    equal(ns.Marks.Glowing("bags").pulses, 0)
    equal(ns.Marks.stats.halo, false)
    equal(#Mock.errors, 0)
end)

scenario("the border on boosted gear is three wide and hugs the slot's edge", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
    end)
    Mock.openBags()
    local button = Mock.ns.Marks.Shown("bags")[1]
    local sides = 0
    for _, frame in ipairs(Mock.frames) do
        if frame.__kind == "Texture" and frame.__blend ~= "ADD" and frame.__shown and frame.__points[1]
            and frame.__points[1][2] == button then
            sides = sides + 1
            check(frame.__height == 3 or frame.__width == 3, "three wide")
            check(math.abs(frame.__points[1][4]) == 1 and math.abs(frame.__points[1][5]) == 1, "one in from the slot's edge")
        end
    end
    equal(sides, 4)
end)

------------------------------------------------------------------------
-- The tooltip line
------------------------------------------------------------------------
scenario("an item's tooltip says in green that its bonus counts here; a bonus that does not count gets no line", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
    end)
    local lines = Mock.hover(FROZEN_HEART)
    equal(#lines, 1)
    equal(lines[1].text, "Biome bonus active here (Snowy)")
    check(lines[1].g == 1.0 and lines[1].r < 0.5, "green")
    equal(#Mock.hover(UTHERS), 0, "Wasteland and Haunted gear in Winterspring: nothing is added")
    equal(#Mock.hover(STAFF_OF_WESTFALL), 0, "zone gear outside its zones: nothing is added")
    equal(ns.Tooltip.stats.lines, 1)
    Mock.travel("Westfall")
    equal(Mock.hover(STAFF_OF_WESTFALL)[1].text, "Zone bonus active here")
    equal(Mock.hover(UTHERS)[1].text, "Biome bonus active here (Wasteland)")
    equal(#Mock.hover(FROZEN_HEART), 0, "and the Snowy gear has lost its line")
    equal(#Mock.hover(6948), 0, "nothing on an item that has no such bonus")
end)

scenario("a set whose place counts but with too few pieces worn says so in grey; elsewhere it says nothing", function()
    start(nil, function(state)
        state.zone = "Eastern Plaguelands"
        state.worn[CHEST] = RIDER[1]
    end)
    local lines = Mock.hover(RIDER[1])
    equal(#lines, 1)
    equal(lines[1].text, "Set bonus (2 pieces): this place counts - 1 of 2 worn")
    check(lines[1].r == lines[1].g and lines[1].g == lines[1].b, "grey")
    Mock.wear(LEGS, RIDER[2])
    lines = Mock.hover(RIDER[1])
    equal(lines[1].text, "Set bonus (2 pieces) active here")
    check(lines[1].g == 1.0 and lines[1].r < 0.5, "green")
    Mock.travel("Elwynn Forest")
    equal(#Mock.hover(RIDER[1]), 0)
end)

scenario("a biome the game has no place for yet is said to be just that", function()
    start()
    local lines = Mock.hover(MOLTEN_HEART)
    equal(#lines, 1)
    equal(lines[1].text, "Biome bonus: Volcanic - the game has no such place yet")
    check(lines[1].r == lines[1].g and lines[1].g == lines[1].b, "grey")
end)

scenario("an unknown item is read from the very tooltip being shown", function()
    local _, state = start(nil, function(state)
        state.zone = "Winterspring"
    end)
    local data = { id = 900040, type = 0, lines = {
        { leftText = "Rimefang Loop" },
        { leftText = "Equip: Improves your chance to get a critical strike by 1.0%. This effect is doubled in Snowy areas." },
    } }
    equal(Mock.hover(900040, data)[1].text, "Biome bonus active here (Snowy)")
    equal(state.asked.itemByID, 0, "no second tooltip was asked for")
end)

scenario("the tooltip line can be switched off; a tooltip whose data is secret is left alone", function()
    start(nil, function(state)
        state.zone = "Winterspring"
    end)
    equal(#Mock.hover(FROZEN_HEART, Mock.SECRET), 0)
    equal(#Mock.hover(FROZEN_HEART, { id = Mock.SECRET, lines = {} }), 0)
    equal(#Mock.hover(900050, { id = 900050, lines = { { leftText = Mock.SECRET }, { leftText = Mock.SECRET } } }), 0)
    Mock.slash("tooltip off")
    equal(#Mock.hover(FROZEN_HEART), 0)
    Mock.slash("tooltip on")
    equal(#Mock.hover(FROZEN_HEART), 1)
end)

------------------------------------------------------------------------
-- Commands and the report
------------------------------------------------------------------------
scenario("the commands are '/biome' and '/biomes'; the longer '/akbiome' and '/akforeverbiomes' still answer", function()
    start()
    local typed = {}
    for index = 1, 9 do
        local word = _G["SLASH_AKFOREVERBIOMES" .. index]
        if word then
            typed[#typed + 1] = word
        end
    end
    equal(table.concat(typed, " "), "/biome /biomes /akbiome /akforeverbiomes")
    Mock.slash("help")
    check(printed("/biome zones") and printed("/biome motion"), "the help speaks of /biome")
    check(not printed("akbiome"), "and of no other spelling")
end)

scenario("'/biome' says where you stand and what of your gear counts there", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.sub = "Everlook"
        state.worn[TRINKET0] = FROZEN_HEART
        state.bags[0][2] = UTHERS
        state.items[FROZEN_HEART] = { name = "Frozen Heart of the Mountain", equip = "INVTYPE_TRINKET" }
        state.items[UTHERS] = { name = "Uther's Strength", equip = "INVTYPE_TRINKET" }
    end)
    Mock.slash("")
    check(printed("Everlook, Winterspring: Forest and Grassland, Snowy, Mountainous, Strongholds and Cities."), table.concat(Mock.printed, " / "))
    check(printed("boosted here, worn: Frozen Heart of the Mountain"))
    check(not printed("Uther's Strength") and not printed("not boosted"), "gear that does not count here is not named")
    check(not printed("none of your gear"))
end)

scenario("'/biome' with gear that counts elsewhere only, and with none at all", function()
    start(nil, function(state)
        state.zone = "Winterspring"
        state.bags[0][2] = UTHERS
        state.items[UTHERS] = { name = "Uther's Strength", equip = "INVTYPE_TRINKET" }
    end)
    Mock.slash("")
    check(printed("none of your gear is boosted here."), table.concat(Mock.printed, " / "))
    check(not printed("Uther's Strength") and not printed("you carry no gear"))
    start()
    Mock.slash("")
    check(printed("you carry no gear whose bonus depends on the place."), table.concat(Mock.printed, " / "))
    check(not printed("none of your gear"))
end)

scenario("'/biome zones snowy' lists the Snowy places; an unknown word lists the biomes", function()
    start()
    Mock.slash("zones snowy")
    check(printed("Snowy (4): Alterac Mountains, Alterac Valley, Dun Morogh, Winterspring."), table.concat(Mock.printed, " / "))
    Mock.slash("zones cavern")
    check(printed("Cavernous or Underground ("))
    Mock.slash("zones volcanic")
    check(printed("Volcanic: the game names no such place yet."))
    Mock.slash("zones moon")
    check(printed("which biome? forest, swamp, wasteland, desert, snowy, mountain, haunted, cavern, city, volcanic."))
    Mock.slash("nonsense")
    check(printed("/biome zones"), "an unknown command lists the commands")
end)

scenario("'/biome diag' writes a report with no frame and no secret in it", function()
    local ns = start(nil, function(state)
        state.zone = "Winterspring"
        state.worn[TRINKET0] = FROZEN_HEART
        state.bags[0][1] = 900001
        state.items[900001] = { name = "Crag Band", equip = "INVTYPE_FINGER", lines = { "Equip: Strength increased by 6 in Mountainous areas." } }
    end)
    Mock.openBags()
    Mock.slash("diag")
    local report = _G.AKForeverBiomesDB.report
    equal(report.where.zone, "Winterspring")
    equal(report.where.biomes, "Forest and Grassland, Snowy, Mountainous")
    equal(report.where.areas[618], "zone")
    equal(report.display.banner, "Forest, Snowy, Mountain")
    equal(report.display.place.under, 6); equal(report.display.place.moved, false, "where the banner sits, to be read afterwards")
    equal(report.display.style, nil); equal(report.display.icons, nil)
    equal(report.marks.glowArt, "atlas"); equal(report.marks.halo, true, "which lights this client had, to be read afterwards")
    equal(report.gear.worn[1].item, FROZEN_HEART); equal(report.gear.worn[1].active, true)
    equal(report.gear.bags[1].parts[1].source, "tooltip")
    equal(report.gear.fromTooltips[900001].biomes, "mountain")
    equal(report.client.tooltipHook, true); equal(report.client.bagHook, true); equal(report.client.mapEvents, true)
    equal(report.marks.bags, 1)
    local function clean(value, path)
        check(value ~= Mock.SECRET, "a secret at " .. path)
        if type(value) == "table" then
            check(type(value.GetObjectType) ~= "function", "a frame at " .. path)
            for k, v in pairs(value) do
                clean(v, path .. "." .. tostring(k))
            end
        end
    end
    clean(report, "report")
    check(printed("report written: Forest and Grassland, Snowy, Mountainous here, 0 errors."))
    local _ = ns
end)

------------------------------------------------------------------------
-- A client that lacks things
------------------------------------------------------------------------
scenario("a client without the minimap, the map, the hooks or the item calls: the rest still works, no error", function()
    local ns = start({ noMinimap = true, noWorldMap = true, noEventRegistry = true, noTooltipHook = true,
        noTimer = true, noExplore = true, noItemTooltips = true, noBagHook = true }, function(state)
        state.zone = "Winterspring"
        state.bags[0][1] = FROZEN_HEART
        state.bags[0][2] = 900060
        state.items[900060] = { name = "Unknown Ring", equip = "INVTYPE_FINGER", lines = { "Equip: +1 in Snowy areas." } }
    end)
    equal(Mock.bannerLine(), nil)
    equal(ns.Where.Text(ns.Where.here.biomes, true, true), "Forest, Snowy, Mountain")
    Mock.openBags()
    Mock.fire("BAG_UPDATE_DELAYED")
    equal(Mock.borders("bags"), "0:1", "the table's gear is still marked; the unknown ring cannot be read")
    Mock.openBank(6, { [1] = FROZEN_HEART })
    equal(Mock.borders("bank"), "tab 6:1")
    Mock.slash("")
    Mock.slash("diag")
    equal(ns.Tooltip.hooked, false)
end)

------------------------------------------------------------------------
-- The family's house rules
------------------------------------------------------------------------
scenario("a whole session touches nothing of Blizzard's and hooks no method of a frame", function()
    start(nil, function(state)
        maps(state)
        state.zone = "Winterspring"
        state.worn[TRINKET0] = FROZEN_HEART
        state.bags[0][1] = FROZEN_HEART
    end)
    Mock.openBags(); Mock.openCharacter(); Mock.showMap(1452)
    Mock.openBank(6, { [1] = FROZEN_HEART })
    Mock.advance(0)
    Mock.travel("Tanaris"); Mock.travel("Winterspring", "Everlook")
    Mock.hover(FROZEN_HEART)
    _G.AKForeverBiomesBanner:Enter(); _G.AKForeverBiomesBanner:Leave()
    Mock.slash("motion off"); Mock.travel("Tanaris"); Mock.slash("motion on")
    Mock.closeBags()
    Mock.slash("diag")
    equal(#Mock.violations, 0, tostring(Mock.violations[1]))
    local hooked = 0
    for name in pairs(Mock.hooks) do
        hooked = hooked + 1
        equal(name, "UpdateContainerFrameAnchors")
    end
    equal(hooked, 1)
end)

scenario("an error inside the addon is kept for the report and handed to the game's error handler once", function()
    local ns = start()
    local function boom() error("boom") end
    ns.SafeCall(boom)
    ns.SafeCall(boom)
    equal(#Mock.errors, 1, "handed on once")
    local count = 0
    for message, times in pairs(ns.errors) do
        check(message:find("boom", 1, true)); equal(times, 2)
        count = count + 1
    end
    equal(count, 1)
    Mock.errors = {}
end)

scenario("somebody's blocked action is written down with the addon it names", function()
    local ns = start()
    Mock.fire("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "UseAction()")
    Mock.fire("ADDON_ACTION_FORBIDDEN", "AKForeverBiomes", Mock.SECRET)
    equal(#ns.blockedActions, 2)
    equal(ns.blockedActions[1].addon, "SomeOtherAddon"); equal(ns.blockedActions[1].ours, false)
    equal(ns.blockedActions[2].ours, true); equal(ns.blockedActions[2].fn, "?")
end)

scenario("another addon can ask where you stand and where a piece's bonus counts", function()
    local heard = 0
    local ns, state = start(nil, function(state)
        state.zone = "Redridge Mountains"
        state.items[900001] = { name = "Crag Band", equip = "INVTYPE_FINGER", lines = { "Equip: Strength increased by 6 in Mountainous areas." } }
        state.items[900002] = { name = "Plain Band", equip = "INVTYPE_FINGER", lines = { "+5 Stamina" } }
    end)
    local api = _G.AKForeverBiomesAPI
    equal(api.version, 1)
    local here = api.Here()
    check(here.biomes.mountain, "Redridge Mountains are Mountainous")
    here.biomes.mountain = nil
    check(api.Here().biomes.mountain, "the answer is a copy: changing it changes nothing here")
    -- an area by its id: Barrow Deeps is Cavernous, whatever ground you stand on
    local deeps = api.Area(16871)
    equal(deeps.biomes.cave, true)
    equal(deeps.biomes.mountain, nil)
    equal(type(deeps.zones), "table")
    deeps.biomes.cave = nil
    equal(api.Area(16871).biomes.cave, true, "a copy")
    equal(api.Area(999999999), nil, "an area no list names")
    equal(api.Area("16871"), nil)
    equal(api.Area(nil), nil)
    local biomes = api.Biomes()
    check(#biomes >= 9, "the biomes that have a place")
    for _, biome in ipairs(biomes) do
        check(biome.key ~= "volcanic", "a biome with no place in the game is not offered")
    end
    local parts = api.Item(900001)
    equal(#parts, 1)
    equal(parts[1].where[1], "mountain")
    equal(parts[1].set, nil)
    equal(api.Item(900002), nil, "a piece with no bonus of a place")
    equal(api.Item("x"), nil)
    equal(api.Counts(parts[1].where, api.Here()), true)
    equal(api.Counts(parts[1].where, { biomes = { snowy = true }, zones = {} }), false)
    equal(api.Counts(nil, nil), false)
    local set = ns.Data.sets[1]
    local setParts = api.Item(set.items[1])
    equal(setParts[#setParts].set.need, set.need, "a set's part says how many pieces it needs")
    api.OnChange(function() heard = heard + 1 end)
    Mock.travel("Winterspring", "Everlook")
    equal(heard, 1, "told when the place changed")
end)

scenario("another addon's listener that is no function is refused, and one that fails stops nothing here", function()
    local heard = 0
    local ns = start(nil, function(state) state.zone = "Redridge Mountains" end)
    local api = _G.AKForeverBiomesAPI
    api.OnChange(nil); api.OnChange("fn"); api.OnChange({})
    api.OnChange(function() error("the other addon broke") end)
    api.OnChange(function() heard = heard + 1 end)
    Mock.travel("Winterspring", "Everlook")
    equal(heard, 1, "the listeners after a failing one are still told")
    equal(Mock.bannerLine(), "Forest, Snowy, Mountain, City", "and the banner followed the move")
    check(api.Here().biomes.snowy, "the place is the new one")
    Mock.errors = {} -- the failure itself was handed to the game's error handler, as any other is
    -- answers for what the tables cannot place: no error, a plain no
    equal(api.Item(nil), nil); equal(api.Item(123456789), nil)
    equal(api.Counts({}, api.Here()), false)
    equal(api.Counts({ "snowy" }, {}), false, "a place with neither biomes nor zones")
    equal(api.Counts({ "snowy" }, { biomes = "x", zones = 5 }), false)
end)

Mock.realPrint("")
Mock.realPrint(passed .. " passed, " .. #failures .. " failed")
if #failures > 0 then
    os.exit(1)
end

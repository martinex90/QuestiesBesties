-- QuestiesBesties: catch-up plans and quest sharing hints, built on Questie's database.
--   partner = a name, or several with a + between them (S.CatchupJoin): every quest at least one of them did
--   S.CatchupZones(partner)        zones where they finished (or hold) quests you haven't done
--   S.CatchupPlan(partner, zone)   those quests grouped: ready / in your log / locked behind a quest / level / not for you
--   S.CatchupState(name, quest)    how far a partner is with a quest (nil = you)
--   S.CatchupCan(name, quest)      could a partner pick it up?
--   S.CatchupChain(partner, quest) every step of the chain a quest is part of
--   S.CatchupStart(partner, zone)  turns the plan into a Path (pick-ups, then turn-ins)
--   S.CatchupNext()                where to go once that path is finished
--   S.ALL_ZONES as the zone        one path through every zone, worked out over a few frames
--   S.CatchupTheirs(who)           the quests you did and they didn't, zone by zone
--   S.ShareCandidates(partner)     what they could share with you, and you with them, when grouped
local ADDON, S = ...
local msg = S.msg

---------------------------------------------------------------------------
-- Questie access (everything through pcall; Questie may be missing or not ready yet)
---------------------------------------------------------------------------
local function mod(name)
    if type(QuestieLoader) ~= "table" or not QuestieLoader.ImportModule then return nil end

    local ok, m = pcall(QuestieLoader.ImportModule, QuestieLoader, name)

    if ok and type(m) == "table" then return m end
end

local function qdb() local db = mod("QuestieDB"); if db and db.QueryQuestSingle then return db end end
function S.HasQuestie() return qdb() ~= nil end

-- One field of a quest from Questie's database (nil when Questie isn't there)
local function Q(qid, key)
    local db = qdb(); if not db then return nil end
    local ok, v = pcall(db.QueryQuestSingle, qid, key)

    if ok then return v end
end

-- One field of an NPC from Questie's database
local function NPC(id, key)
    local db = qdb(); if not (db and db.QueryNPCSingle) then return nil end
    local ok, v = pcall(db.QueryNPCSingle, id, key); if ok then return v end
end

-- One field of a world object from Questie's database
local function OBJ(id, key)
    local db = qdb(); if not (db and db.QueryObjectSingle) then return nil end
    local ok, v = pcall(db.QueryObjectSingle, id, key); if ok then return v end
end

-- Test mode: Questie's own checks read your real character, so judge by the made-up done list instead
local function testMissing(qid)
    local pre = Q(qid, "preQuestSingle"); local grp = Q(qid, "preQuestGroup")

    if type(pre) == "table" and #pre > 0 then
        local any = false

        for _, preQid in ipairs(pre) do if S.IsFlaggedDone(preQid) then any = true end end

        if not any then return pre[1] end
    end

    if type(grp) == "table" then for _, preQid in ipairs(grp) do if preQid > 0 and not S.IsFlaggedDone(preQid) then return preQid end end end
end

-- Can you pick this quest up now? (Questie's own check; test mode judges by prerequisites only)
local function doable(qid)
    if S.testMode then return testMissing(qid) == nil end

    local db = qdb(); if not (db and db.IsDoable) then return nil end
    local ok, v = pcall(db.IsDoable, qid); if ok then return v and true or false end
end

-- Questie's brief reason a quest isn't available to you ("Unavailable: Profession missing"), and its state.
-- Questie 12.21 (the Forever build) takes (questId, returnText, returnBrief, withRequirements), older ones (questId, debugPrint, returnText,
-- returnBrief): true, true, true gets the brief text from both. With returnText false, 12.21 gives "".
local function whyNot(qid)
    if S.testMode then return testMissing(qid) and "Unavailable: Incomplete pre-quest" or "Available" end

    local db = qdb(); if not (db and db.IsDoableVerbose) then return nil end
    local ok, text, _, state = pcall(db.IsDoableVerbose, qid, true, true, true)

    if ok then return text, state end
end

-- The world map (uiMapID) for one of Questie's zone ids
local function uiMapFor(areaId)
    local zone = mod("ZoneDB")

    if not (zone and zone.GetUiMapIdByAreaId and areaId) then return nil end

    -- 0 = an area Questie keeps off the map, like Deeprun Tram
    local ok, v = pcall(zone.GetUiMapIdByAreaId, zone, areaId); if ok and v ~= 0 then return v end
end

-- The zone a sub-area belongs to, so caves and towns group with their zone
local function parentZone(areaId)
    local zone = mod("ZoneDB")

    if not (zone and zone.GetParentZoneId and areaId) then return areaId end

    local ok, v = pcall(zone.GetParentZoneId, zone, areaId); if ok and v then return v end

    return areaId
end

-- A map's name from the game, if it has one
local function mapName(uiMap)
    if uiMap and C_Map and C_Map.GetMapInfo then local ok, info = pcall(C_Map.GetMapInfo, uiMap); if ok and info and info.name then return info.name end end

    return nil
end

-- A name for an area with no world map of its own (dungeons, class or event quest groups):
-- Questie's zone names first (it also says which are dungeons), then the game's area table,
-- then Questie's quest categories (negative ids, like Hunter or Seasonal).
local function areaName(areaId)
    local l = mod("l10n")

    if l and type(l.zoneLookup) == "table" then
        for cont, list in pairs(l.zoneLookup) do
            local n = type(list) == "table" and list[areaId]

            if type(n) == "string" and n ~= "" then return n .. (cont == 9 and " (dungeon)" or "") end
        end
    end

    if C_Map and C_Map.GetAreaInfo and areaId and areaId > 0 then
        local ok, n = pcall(C_Map.GetAreaInfo, areaId); if ok and type(n) == "string" and n ~= "" then return n end
    end

    if l and type(l.questCategoryLookup) == "table" then
        local n = l.questCategoryLookup[areaId]; if type(n) == "string" and n ~= "" then return n .. " quests" end
    end

    return nil
end

S.CatchupAreaName = areaName

-- What the zone list calls an area
function S.CatchupZoneName(areaId) return mapName(uiMapFor(areaId)) or areaName(areaId) or ("Zone " .. areaId) end

local function name(qid) return S.QuestName(qid) end

-- The entrance of a dungeon, as { map =, x =, y =, dungeon = its area id }; nil when the area isn't one. Questie puts what's
-- inside a dungeon at -1, -1.
local function entrance(area)
    local zone = mod("ZoneDB")

    if not (area and zone and zone.GetDungeonLocation) then return nil end

    area = parentZone(area)

    local ok, doors = pcall(zone.GetDungeonLocation, zone, area)
    local door = ok and type(doors) == "table" and doors[1]
    local map = type(door) == "table" and door[2] and door[3] and uiMapFor(door[1])

    return map and { map = map, x = door[2], y = door[3], dungeon = area } or nil
end

-- The entrance of the dungeon a list of spawns is in, for spawns without a spot on a world map. The lowest area id when
-- there are more.
local function inDungeon(spawns)
    local best

    for area, list in pairs(spawns) do
        local door = type(area) == "number" and type(list) == "table" and #list > 0 and entrance(area)

        if door and (not best or door.dungeon < best.dungeon) then best = door end
    end

    return best
end

-- Where an NPC ("npc") or object ("object") is: its name, its first spawn (areaId, x, y, map), every spawn in that zone,
-- and for an NPC that walks about, Questie's paths there. nil when Questie doesn't know it.
local function place(kind, id)
    local fetch = kind == "npc" and NPC or OBJ
    local nm = fetch(id, "name")

    if not nm then return nil end

    local loc = { kind = kind, id = id, name = nm, spawns = {}, paths = {} }
    local spawns = fetch(id, "spawns")

    if type(spawns) == "table" then
        for a, list in pairs(spawns) do
            if type(list) == "table" and list[1] and list[1][1] and list[1][1] > 0 then loc.area, loc.x, loc.y = a, list[1][1], list[1][2]; break end
        end
    end

    loc.map = uiMapFor(loc.area)

    local door = not loc.map and type(spawns) == "table" and inDungeon(spawns)

    -- in a dungeon: its entrance
    if door then loc.area, loc.x, loc.y, loc.map, loc.dungeon = door.dungeon, door.x, door.y, door.map, door.dungeon; loc.spawns = { { x = door.x, y = door.y } } return loc end
    if not loc.area then return loc end

    for _, point in ipairs(spawns[loc.area]) do if point[1] and point[1] > 0 then loc.spawns[#loc.spawns + 1] = { x = point[1], y = point[2] } end end

    local ways = kind == "npc" and NPC(id, "waypoints")
    local list = type(ways) == "table" and ways[loc.area]

    for _, path in ipairs(type(list) == "table" and list or {}) do
        local points = {}

        for _, point in ipairs(type(path) == "table" and path or {}) do
            if type(point) == "table" and point[1] and point[1] > 0 then points[#points + 1] = { x = point[1], y = point[2] } end
        end

        if #points > 1 then loc.paths[#loc.paths + 1] = points end
    end

    return loc
end

-- Where a quest starts / ends: the NPC, else the object (see place)
local function spot(by)
    if type(by) ~= "table" then return nil end

    local npcs, objs = by[1], by[2]
    local npcId = type(npcs) == "table" and npcs[1]
    local objId = type(objs) == "table" and objs[1]

    return (npcId and place("npc", npcId)) or (objId and place("object", objId)) or nil
end

-- An item's name: Questie's, else the game's, else nil
local function itemName(id)
    local db = qdb()

    if db and db.QueryItemSingle then
        local ok, nm = pcall(db.QueryItemSingle, id, "name")

        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end

    if C_Item and C_Item.GetItemNameByID then
        local ok, nm = pcall(C_Item.GetItemNameByID, id)

        if ok and type(nm) == "string" and nm ~= "" then return nm end
    end
end

function S.PrereqSpot(qid) return spot(Q(qid, "startedBy")) end
function S.QuestieNPC(id, key) return NPC(id, key) end

-- Where a quest starts and ends: { pickup = place, turnin = place }. A quest an item starts has pickup = { kind = "item", name = }.
function S.QuestLocations(qid)
    local by = Q(qid, "startedBy")
    local out = { pickup = spot(by), turnin = spot(Q(qid, "finishedBy")) }
    local items = type(by) == "table" and by[3]

    if not out.pickup and type(items) == "table" and items[1] then out.pickup = { kind = "item", id = items[1], name = itemName(items[1]) or "an item" } end

    return out
end

-- The breadcrumb to a quest that's in a log (yours without one), or nil. It only sends you to that quest's giver and you can do
-- without it, but once you have it, it has to be handed in first.
local function breadcrumbIn(qid, log)
    local crumbs = Q(qid, "breadcrumbs")

    for _, crumb in ipairs(type(crumbs) == "table" and crumbs or {}) do if (log or S.log)[crumb] then return crumb end end
end

-- A quest's levels and what it needs, for the details window: { level = needed, qlevel = its own, before = "A or B" (earlier quests
-- you still need: any one of preQuestSingle, all of preQuestGroup, a breadcrumb you have), canTake = can you pick it up now? }
function S.QuestFacts(qid)
    local facts = { level = Q(qid, "requiredLevel") or 0, qlevel = Q(qid, "questLevel") or 0 }

    facts.canTake = facts.level <= (UnitLevel("player") or 0) and not S.log[qid] and not S.IsFlaggedDone(qid) and doable(qid) or false

    local pre, grp = Q(qid, "preQuestSingle"), Q(qid, "preQuestGroup")
    local names, doneOne = {}, false

    for _, preQid in ipairs(type(pre) == "table" and pre or {}) do
        if preQid > 0 then if S.IsFlaggedDone(preQid) then doneOne = true else names[#names + 1] = name(preQid) end end
    end

    if #names > 0 and not doneOne then facts.before = table.concat(names, " or ") end

    names = {}

    for _, preQid in ipairs(type(grp) == "table" and grp or {}) do if preQid > 0 and not S.IsFlaggedDone(preQid) then names[#names + 1] = name(preQid) end end

    local crumb = breadcrumbIn(qid)

    if crumb then names[#names + 1] = name(crumb) end
    if #names > 0 then facts.before = (facts.before and (facts.before .. ", ") or "") .. table.concat(names, ", ") end

    return facts
end

-- The game's own texts for a quest: the story and what it asks. Only while it's in your log; nil for what isn't there.
local function logTexts(qid)
    if not S.log[qid] then return nil end

    local index = C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(qid) or S.log[qid].index
    local ok, story, asks = pcall(GetQuestLogQuestText, index)

    -- A text with something in it, or nil
    local function filled(text) return ok and type(text) == "string" and text:find("%S") and text or nil end

    return filled(story), filled(asks)
end

-- A quest's full text, what the quest giver says; nil when it isn't in your log
function S.QuestText(qid) return (logTexts(qid)) end

-- What a quest asks of you, in a few sentences: Questie's text, else the game's while the quest is in your log; nil without either
function S.QuestSummary(qid)
    local parts, out = Q(qid, "objectivesText"), {}

    for _, part in ipairs(type(parts) == "table" and parts or {}) do if part ~= "" then out[#out + 1] = part end end

    if #out == 0 then out[1] = select(2, logTexts(qid)) end

    return #out > 0 and (table.concat(out, " "):gsub("<name>", (UnitName("player") or "you"):match("^%S+") or "you")) or nil
end

local askedFor = {}   -- the quests the game has been asked about: it gets what it doesn't know from the server

-- A quest's rewards, also for one that isn't in your log: { xp =, money = in copper, items = what you get, choices = what you pick
-- one of, both { { id =, name =, icon =, count =, quality = }, ... }, rep = { { name =, value = }, ... } }. The game may need a
-- moment for the items the first time: ask again a little later. Reputation, and experience the game doesn't say, are Questie's.
function S.QuestRewards(qid)
    local rewards = { xp = 0, money = 0, items = {}, choices = {}, rep = {} }

    if not askedFor[qid] then
        askedFor[qid] = true

        if C_QuestLog and C_QuestLog.RequestLoadQuestByID then pcall(C_QuestLog.RequestLoadQuestByID, qid) end
        if C_TaskQuest and C_TaskQuest.RequestPreloadRewardData then pcall(C_TaskQuest.RequestPreloadRewardData, qid) end
    end

    -- A number from the game or Questie, 0 when there is none
    local function number(fn, ...)
        local ok, n = pcall(fn, ...)

        return ok and tonumber(n) or 0
    end

    local questXP, reputation = mod("QuestXP"), mod("QuestieReputation")

    rewards.money = number(GetQuestLogRewardMoney, qid)
    rewards.xp = number(GetQuestLogRewardXP, qid)

    if rewards.xp <= 0 and questXP and questXP.GetQuestLogRewardXP then rewards.xp = number(questXP.GetQuestLogRewardXP, questXP, qid, false) end

    -- Reads one of the two lists of items
    local function read(list, count, info)
        for i = 1, number(count, qid) do
            local ok, itemName, icon, amount, quality, _, id = pcall(info, i, qid)

            if ok and (id or itemName) then list[#list + 1] = { id = id, name = itemName ~= "" and itemName or "...", icon = icon, count = tonumber(amount) or 1, quality = quality } end
        end
    end

    read(rewards.items, GetNumQuestLogRewards, GetQuestLogRewardInfo)
    read(rewards.choices, GetNumQuestLogChoices, GetQuestLogChoiceInfo)

    -- a city's allies get a small share too: only what matters, half of the biggest and up
    local ok, factions = pcall(function() return reputation.GetReputationReward(qid) end)
    local most = 0

    if not ok or type(factions) ~= "table" then factions = {} end

    for _, pair in pairs(factions) do most = math.max(most, math.abs(tonumber(pair[2]) or 0)) end
    for _, pair in pairs(factions) do
        local value = tonumber(pair[2]) or 0
        local found, faction = pcall(function() return reputation.GetFactionName(pair[1]) end)

        if value ~= 0 and math.abs(value) >= most / 2 and found and faction then rewards.rep[#rewards.rep + 1] = { name = faction, value = value } end
    end

    table.sort(rewards.rep, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)

    return rewards
end

-- A place as text: "Warden Tal, Riverglades, Westwind Camp (40, 60)". The town or cave comes from the game, where it has a
-- map of its own at that spot.
function S.SpotText(sp)
    if not sp then return nil end

    local parts = { sp.name }
    local zone = (sp.map and mapName(sp.map)) or (sp.area and areaName(sp.area))

    if sp.dungeon then return ("%s, %s, entrance in %s (%.0f, %.0f)"):format(sp.name, S.CatchupZoneName(sp.dungeon), zone or "another zone", sp.x, sp.y) end
    if zone then parts[#parts + 1] = zone end
    if sp.map and sp.x and C_Map and C_Map.GetMapInfoAtPosition then
        local ok, info = pcall(C_Map.GetMapInfoAtPosition, sp.map, sp.x / 100, sp.y / 100)
        local sub = ok and type(info) == "table" and info.mapID ~= sp.map and info.name

        if type(sub) == "string" and sub ~= "" and sub ~= zone then parts[#parts + 1] = sub end
    end

    return table.concat(parts, ", ") .. (sp.x and (" (%.0f, %.0f)"):format(sp.x, sp.y) or "")
end

-- Zone key for a quest: the parent area id from zoneOrSort, else the quest giver's zone. nil = unknown.
local function zoneOf(qid)
    local zone = Q(qid, "zoneOrSort")

    if type(zone) == "number" and zone > 0 then return parentZone(zone) end

    local s = spot(Q(qid, "startedBy"))

    if s and s.area then return parentZone(s.area) end

    return nil
end

-- The name of the zone a quest is listed under, or nil
local function zoneName(qid)
    local area = zoneOf(qid)

    return area and (mapName(uiMapFor(area)) or areaName(area)) or nil
end

-- Test mode only: real Horde-or-shared quest ids from Questie, by zone. all = every quest in that zone,
-- otherwise up to `few` per zone, levels `maxLvl` and under. Returns { [areaId] = { qid, ... } }.
function S.TestQuestPicks(zones, few, maxLvl)
    local out = {}

    if not S.HasQuestie() then return out end

    local want = {}

    for area, all in pairs(zones) do want[area] = all; out[area] = {} end

    -- Is a quest open to Horde races? Questie stores races as bit flags
    local function horde(r)   -- Orc 2, Undead 16, Tauren 32, Troll 128
        if not r or r == 0 then return true end

        for _, b in ipairs({ 2, 16, 32, 128 }) do if math.floor(r / b) % 2 == 1 then return true end end

        return false
    end

    for qid = 1, 12000 do
        local zone = Q(qid, "zoneOrSort")

        if type(zone) == "number" and zone > 0 then
            local area = parentZone(zone)
            local all = want[area]

            if all ~= nil and (all or #out[area] < few) then
                local lvl = Q(qid, "requiredLevel") or 0

                if horde(Q(qid, "requiredRaces")) and (all or lvl <= maxLvl) then out[area][#out[area] + 1] = qid end
            end
        end
    end

    return out
end

---------------------------------------------------------------------------
-- Catch-up: quests a partner has done (or holds) that you haven't
---------------------------------------------------------------------------
local cache = {}

-- Several partners at once go by one name, "Ann+Bea", wherever a partner's name goes: no character has a + in its name.
-- Their quests put together, by that name: { stamp =, snap = }
local together = {}

-- The partners behind a name whose quests are here, in alphabetical order
function S.CatchupMembers(who)
    local out = {}

    for one in (who or ""):gmatch("[^+]+") do if S.snaps[one] then out[#out + 1] = one end end

    return out
end

-- The name for these partners together, or nil for nobody
function S.CatchupJoin(names)
    table.sort(names)

    return #names > 0 and table.concat(names, "+") or nil
end

-- Is this more than one partner?
local function several(who) return who ~= nil and who:find("+", 1, true) ~= nil and #S.CatchupMembers(who) > 1 end

-- What to call them: a partner's name, or "3 partners"
function S.CatchupLabel(who)
    local members = S.CatchupMembers(who)

    return #members > 1 and #members .. " partners" or S.PartnerLabel(members[1] or who)
end

-- A partner's quests. For several: every quest at least one of them has done or holds.
local function snapOf(who)
    local members = S.CatchupMembers(who)

    if #members < 2 then return S.snaps[members[1]] end

    local stamp = {}

    for i, one in ipairs(members) do stamp[i] = one .. ":" .. tostring(S.snaps[one]) .. ":" .. (S.snaps[one].seq or 0) end

    stamp = table.concat(stamp, "+")

    local known = together[who]

    if known and known.stamp == stamp then return known.snap end

    local snap = { completed = {}, log = {}, seq = stamp }

    for _, one in ipairs(members) do
        for qid in pairs(S.snaps[one].completed or {}) do snap.completed[qid] = true end
        for qid, quest in pairs(S.snaps[one].log or {}) do snap.log[qid] = snap.log[qid] or quest end
    end

    together[who] = { stamp = stamp, snap = snap }

    return snap
end

-- How far you (name = nil) or a partner are with a quest: "done" (turned in), "ready" (to turn in), "log" or "none".
-- Second, in the log only: what's been counted, "3/8", or the objectives finished, "1/3".
function S.CatchupState(name, qid)
    local snap = name and S.snaps[name]

    if name and not snap then return "none" end
    if name and snap.completed and snap.completed[qid] or not name and S.IsFlaggedDone(qid) then return "done" end

    local quest = (name and snap.log or S.log)[qid]

    if not quest then return "none" end
    if quest.complete then return "ready" end

    local objs = quest.objs

    if not name then
        objs = {}

        for i, objective in ipairs(S.ObjectiveList and S.ObjectiveList(qid, quest.index) or {}) do objs[i] = objective.text or "" end
    end

    local progress = S.QuestProgress and S.QuestProgress({ objs = objs })

    return "log", progress and progress:gsub("^(%d+) of (%d+) done$", "%1/%2") or nil
end

-- Who to catch up to: the partners who are switched on (Sync tab) and whose quests are here, together. Nil for nobody.
function S.CatchupWho()
    local names = {}

    for i, one in ipairs(S.ShownPartners()) do names[i] = one.name end

    return S.CatchupJoin(names)
end

-- Forgets the lists of groups of partners that aren't looked at or followed any more: there are many ways to tick them
local function forgetGroups(but)
    local followed = QuestiesBestiesDB.catchup and QuestiesBestiesDB.catchup.who

    for _, known in ipairs({ cache, together }) do
        for who in pairs(known) do if who:find("+", 1, true) and who ~= but and who ~= followed then known[who] = nil end end
    end
end

-- A cheap fingerprint of your finished quests and your log, so the zone list is only rebuilt when they change. Handing a
-- quest in moves it from one to the other, so they're counted apart.
local function myStamp()
    local done, doneIds, held, heldIds, ready = 0, 0, 0, 0, 0

    for qid in pairs(S.completed or {}) do done, doneIds = done + 1, doneIds + qid end
    for qid, entry in pairs(S.log or {}) do held, heldIds, ready = held + 1, heldIds + qid, ready + (entry.complete and qid or 0) end

    return table.concat({ done, doneIds, held, heldIds, ready }, "/")
end

-- Asks one of the game's functions for a grey range: a number of levels, or nil
local function askRange(fn, unit)
    if type(fn) ~= "function" then return nil end

    local ok, range = pcall(fn, unit)

    if ok and type(range) == "number" and range > 0 then return range end
end

-- How many levels under you a quest can be before the game shows it grey, or nil when the client doesn't say.
-- WoW Forever has it as C_QuestLog.GetTrivialRange, other clients under one of the other names.
local function greyRange()
    return askRange(C_QuestLog and C_QuestLog.GetTrivialRange) or askRange(UnitQuestTrivialLevelRange, "player") or askRange(GetQuestGreenRange, "player")
end

-- Is this quest grey for you? No when Questie doesn't know its level (or it scales with yours).
local function isGrey(qid, myLevel, range)
    local level = Q(qid, "questLevel")

    return type(level) == "number" and level > 0 and myLevel - level > range
end

-- A quest's level, as Questie has it
local function paperLevel(qid) return Q(qid, "questLevel") end

-- The levels of these quests, which levelFor gives for one: the lowest, the highest and the one nearest yours. nil when none is
-- known (or they all scale).
local function levelSpan(quests, levelFor, myLevel)
    local low, high, near

    for _, quest in ipairs(quests) do
        local level = levelFor(quest)

        if type(level) == "number" and level > 0 then
            low, high = math.min(low or level, level), math.max(high or level, level)

            local off, best = math.abs(level - myLevel), near and math.abs(near - myLevel)

            if not best or off < best or (off == best and level < near) then near = level end
        end
    end

    return low and { low = low, high = high, near = near } or nil
end

-- A quest level in the game's difficulty colour, as "|cffrrggbb": red, orange, yellow, green or grey, like the quest log.
-- The game's GetQuestDifficultyColor when it has one, else the same steps with its grey range. nil for no level (scales).
function S.QuestLevelColor(level)
    if type(level) ~= "number" or level <= 0 then return nil end

    local color

    if type(GetQuestDifficultyColor) == "function" then
        local ok, c = pcall(GetQuestDifficultyColor, level)

        if ok and type(c) == "table" and type(c.r) == "number" then color = c end
    end

    if not color then
        local diff, range = level - (UnitLevel("player") or 0), greyRange()

        if diff >= 5 then color = { r = 1, g = .1, b = .1 }
        elseif diff >= 3 then color = { r = 1, g = .5, b = .25 }
        elseif diff >= -2 then color = { r = 1, g = .82, b = 0 }
        elseif not range or -diff <= range then color = { r = .25, g = .75, b = .25 }
        else color = { r = .5, g = .5, b = .5 } end
    end

    return ("|cff%02x%02x%02x"):format(math.floor(color.r * 255 + .5), math.floor(color.g * 255 + .5), math.floor(color.b * 255 + .5))
end

-- Marks the listed quests this one needs first, all the way up its chain. Every quest of preQuestGroup is needed;
-- any one of preQuestSingle will do, so none of those once you've done one. completed: a partner's finished quests, to go by those.
local function markNeeded(qid, listed, needed, depth, completed)
    if depth > 30 then return end

    local grp, pre = Q(qid, "preQuestGroup"), Q(qid, "preQuestSingle")
    local wants = {}

    if type(grp) == "table" then for _, preQid in ipairs(grp) do wants[#wants + 1] = preQid end end
    if type(pre) == "table" then
        local doneOne = false

        for _, preQid in ipairs(pre) do if preQid > 0 and (completed and completed[preQid] or not completed and S.IsFlaggedDone(preQid)) then doneOne = true end end

        if not doneOne then for _, preQid in ipairs(pre) do wants[#wants + 1] = preQid end end
    end

    for _, preQid in ipairs(wants) do
        if preQid > 0 and listed[preQid] and not needed[preQid] then
            needed[preQid] = true

            markNeeded(preQid, listed, needed, depth + 1, completed)
        end
    end
end

-- The quests you've hidden from Catch-up, by number; one you pick up or finish isn't hidden any more
local hideCount = 0     -- goes up with every change, so the lists are made again

local function hiddenQuests() QuestiesBestiesDB.hiddenQuests = QuestiesBestiesDB.hiddenQuests or {}; return QuestiesBestiesDB.hiddenQuests end

function S.QuestHidden(qid) return hiddenQuests()[qid] == true end

-- Hides a quest from Catch-up, or shows it again; without a number it shows all of them again
function S.HideQuest(qid, hide)
    if hide and not next(hiddenQuests()) then msg(name(qid) .. " is hidden. Hidden quests are at the bottom of the Catch-up list.") end
    if qid then hiddenQuests()[qid] = hide or nil else QuestiesBestiesDB.hiddenQuests = {} end

    hideCount = hideCount + 1

    local catchup = QuestiesBestiesDB.catchup

    -- hiding the quest a path is for ends it
    if S.catchupLabel and catchup and not S.CatchupStart(catchup.who, catchup.zone, true) and catchup.zone == S.PICKED then S.StopFollowing() end

    S.UI_Update()
end

-- Is this quest hidden, or does it need one first that is? memo: what's known so far.
local function heldBack(qid, memo, depth)
    if S.log[qid] or S.IsFlaggedDone(qid) then return false end
    if memo[qid] ~= nil then return memo[qid] end

    memo[qid] = S.QuestHidden(qid)

    if memo[qid] or depth > 30 then return memo[qid] end

    local grp, pre = Q(qid, "preQuestGroup"), Q(qid, "preQuestSingle")

    -- every quest of the group is needed, and one of the others
    for _, preQid in ipairs(type(grp) == "table" and grp or {}) do if preQid > 0 and heldBack(preQid, memo, depth + 1) then memo[qid] = true end end

    local open, held = false, false

    for _, preQid in ipairs(type(pre) == "table" and pre or {}) do
        if preQid > 0 then if heldBack(preQid, memo, depth + 1) then held = true else open = true end end
    end

    memo[qid] = memo[qid] or held and not open

    return memo[qid]
end

-- Your two options for leaving quests out of the list: low-level ones, and ones you can't take. Both are on unless you turn them off.
local function hideOptions() return S.Opt("catchupHideGrey", true), S.Opt("catchupHideUnavailable", true) end

-- Can this quest be hidden (or shown again)? One a partner in the list did, that you haven't done or picked up.
function S.CanHideQuest(qid)
    if S.log[qid] or S.IsFlaggedDone(qid) then return false end
    if S.QuestHidden(qid) then return true end

    for _, one in ipairs(S.ShownPartners()) do if one.sn.completed and one.sn.completed[qid] or one.sn.log[qid] then return true end end

    return false
end

-- Zones: { { key=areaId, name=, map=uiMapId, quests={qid,...}, count= }, ... } sorted by name
function S.CatchupZones(partner)
    local snap = snapOf(partner)

    if not snap then return {} end
    if not S.HasQuestie() then return nil end

    S.Refresh()

    local hideGrey, hideUnavailable = hideOptions()
    local options = tostring(S.Opt("catchupLog", false)) .. ":" .. tostring(hideGrey) .. ":" .. tostring(hideUnavailable) .. ":" .. hideCount
    local myLevel = UnitLevel("player") or 0
    local stamp = (snap.seq or 0) .. ":" .. myStamp() .. ":" .. myLevel .. ":" .. options
    local c = cache[partner]

    if c and c.stamp == stamp then return c.zones end

    local byZone = {}
    local range = hideGrey and greyRange()
    local reach = {}
    local listed, grey, needed = {}, {}, {}

    -- Lists one of the partner's quests, unless you've done it already or Options leave it out. Never one in your log.
    local function consider(qid)
        if S.IsFlaggedDone(qid) then return end
        if hideUnavailable and S.CatchupUnavailable(qid, reach, myLevel) then return end

        listed[qid] = true

        if range and not S.log[qid] and isGrey(qid, myLevel, range) then grey[qid] = true end
    end

    for qid in pairs(snap.completed or {}) do consider(qid) end

    -- quests they only picked up (not turned in) stay out unless you ask for them in Options
    if S.Opt("catchupLog", false) then
        for qid in pairs(snap.log or {}) do if not (snap.completed and snap.completed[qid]) then consider(qid) end end
    end

    -- the ones you've hidden, and what needs one of those first
    local hidden, held = {}, {}

    for qid in pairs(hiddenQuests()) do if S.log[qid] or S.IsFlaggedDone(qid) then hiddenQuests()[qid] = nil end end

    for qid in pairs(next(hiddenQuests()) and listed or {}) do
        if S.QuestHidden(qid) then hidden[#hidden + 1] = qid end
        if heldBack(qid, held, 0) then listed[qid] = nil end
    end

    -- a grey quest stays when a listed quest that isn't grey needs it first: the start of a long chain shows where to begin
    if next(grey) then for qid in pairs(listed) do if not grey[qid] then markNeeded(qid, listed, needed, 0) end end end

    local low = 0

    for qid in pairs(listed) do
        local shown = needed[qid] or not grey[qid]
        local zone = shown and zoneOf(qid)

        if not shown then low = low + 1 end

        if zone then
            byZone[zone] = byZone[zone] or {}
            byZone[zone][#byZone[zone] + 1] = qid
        end
    end

    local zones = {}

    for area, list in pairs(byZone) do
        local map = uiMapFor(area)

        table.sort(list)

        zones[#zones + 1] = { key = area, map = map, name = S.CatchupZoneName(area), quests = list, count = #list, levels = levelSpan(list, paperLevel, myLevel) }
    end

    table.sort(zones, function(a, b) return a.name < b.name end)

    forgetGroups(partner)

    cache[partner] = { stamp = stamp, zones = zones, plans = {}, hidden = hidden, low = low }

    return zones
end

-- The zone in this list you're standing in, if any. The game often reports a smaller map than the
-- zone's own (a city, a cave, a floor), so walk up the parent maps, then fall back to the zone name.
function S.CatchupHere(zones)
    if not zones then return nil end

    local byMap, byName = {}, {}

    for _, zone in ipairs(zones) do
        if zone.map then byMap[zone.map] = byMap[zone.map] or zone end

        byName[(zone.name:gsub(" %(dungeon%)$", "")):lower()] = zone
    end

    local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")

    for _ = 1, 6 do
        if not m or m == 0 then break end
        if byMap[m] then return byMap[m] end

        local ok, info = pcall(C_Map.GetMapInfo, m)

        if not (ok and info) then break end
        if info.name and byName[info.name:lower()] then return byName[info.name:lower()] end
        if info.mapType and info.mapType <= 2 then break end   -- continent or wider: stop climbing

        m = info.parentMapID
    end

    for _, fn in ipairs({ GetRealZoneText, GetZoneText }) do
        local n = fn and fn()

        if n and n ~= "" and byName[n:lower()] then return byName[n:lower()] end
    end

    return nil
end

---------------------------------------------------------------------------
-- Long work in slices: a path through every zone reads a thousand quests, so it's spread over frames (runJob below)
---------------------------------------------------------------------------
-- The zone key of the path through every zone
S.ALL_ZONES = "all"

-- Milliseconds of work in one frame: while you wait for a path, and while you're playing on
local SLICE, QUIET_SLICE = 8, 3
local clock = debugprofilestop or function() return GetTime() * 1000 end
local sliceEnd

-- Waits for the next frame once this frame's slice is used up. Only pauses a job; does nothing for anyone else.
local function breathe()
    if sliceEnd and clock() > sliceEnd then coroutine.yield() end
end

-- The plan for one zone. Returns { groups = { {key, title, items={...}} }, total=, theirs=, mine= }
-- item: { qid, name, state, why, after (quest name), level, giver (spot), turnin (spot), inLog }
local STATE_ORDER = { ready = 1, inlog = 2, locked = 3, level = 4, other = 5 }

-- Questie's brief reasons ("Unavailable: Exclusive quest completed") in plain words
local PLAIN = { ["exclusive quest completed"] = "another quest replaced it", ["exclusive quest in quest log"] = "you took a different quest instead",
    ["class requirement"] = "wrong class", ["race requirement"] = "wrong race", ["profession missing"] = "needs a profession", ["profession skill"] = "needs more profession skill",
    ["profession rank"] = "needs a higher profession rank", ["event inactive"] = "holiday quest, not active now", ["automatically blacklisted"] = "Questie hides this one",
    ["disabling quest is active"] = "blocked by a quest in your log", ["disabling quest already turned in"] = "blocked by a quest you finished", ["incomplete pre-quest"] = "needs an earlier quest",
    ["incomplete pre-quest group"] = "needs earlier quests", ["reputation requirement"] = "needs reputation", ["a breadcrumb is active"] = "needs an earlier quest" }
-- Questie's "Unavailable: reason" text without the prefix, for showing in the list
function S.PlainReason(text)
    if type(text) ~= "string" or text == "" then return "not available to you" end

    local r = text:gsub("^[^:]*:%s*", "")

    return PLAIN[r:lower()] or r
end

-- Questie's reasons that an earlier quest clears; any other reason it names stays after that quest is done
local PREREQ_REASONS = { ["incomplete pre-quest"] = true, ["incomplete pre-quest group"] = true, ["a breadcrumb is active"] = true }

-- Class ids by the game's class token. Questie's requiredClasses has bit 2^(id - 1) set for each class allowed.
local CLASS_IDS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8, WARLOCK = 9, MONK = 10, DRUID = 11,
    DEMONHUNTER = 12, EVOKER = 13 }

-- Can a character of this class (a token like "DRUID") take the quest? Yes when the quest has no class limit or the class is unknown.
local function classOK(qid, classToken)
    local flags = Q(qid, "requiredClasses")
    local id = classToken and CLASS_IDS[classToken]

    if type(flags) ~= "number" or flags <= 0 or not id then return true end

    return math.floor(flags / 2 ^ (id - 1)) % 2 == 1
end

-- Can your race take the quest? Asks Questie, which knows WoW Forever's own races; yes when it can't tell.
local function raceOK(qid)
    local flags = Q(qid, "requiredRaces")

    if type(flags) ~= "number" or flags <= 0 then return true end

    local player = mod("QuestiePlayer")

    if not (player and player.HasRequiredRace) then return true end

    local ok, v = pcall(player.HasRequiredRace, flags)

    return not ok or v ~= false
end

-- Class names by token, and tokens by class id, for naming who a quest is for
local CLASS_NAMES =
{
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest", DEATHKNIGHT = "Death Knight", SHAMAN = "Shaman",
    MAGE = "Mage", WARLOCK = "Warlock", MONK = "Monk", DRUID = "Druid", DEMONHUNTER = "Demon Hunter", EVOKER = "Evoker"
}

local CLASS_BY_ID = {}

for token, id in pairs(CLASS_IDS) do CLASS_BY_ID[id] = token end

-- Race names by Questie's race bit (2^PlayableRaceBit, from QuestieDB.raceKeys), WoW Forever's Skyborne included
local RACE_BITS =
{
    { 1, "Human" }, { 2, "Orc" }, { 4, "Dwarf" }, { 8, "Night Elf" }, { 16, "Undead" }, { 32, "Tauren" }, { 64, "Gnome" }, { 128, "Troll" }, { 256, "Goblin" },
    { 512, "Blood Elf" }, { 1024, "Draenei" }, { 2097152, "Worgen" }, { 8388608, "Pandaren" }, { 16777216, "Pandaren" }, { 33554432, "Pandaren" },
    { 4294967296, "High Order Skyborne" }, { 8589934592, "Windshaper Skyborne" }
}

-- "Warrior only", "Hunter or Druid only", "Paladin, Priest or Mage only"; nil for no names or more than three
local function onlyText(names)
    if #names == 0 or #names > 3 then return nil end
    if #names == 1 then return names[1] .. " only" end

    return table.concat(names, ", ", 1, #names - 1) .. " or " .. names[#names] .. " only"
end

-- Who a quest is for by class, as "Warrior only", or nil when it has no class limit
local function classText(qid)
    local flags = Q(qid, "requiredClasses")

    if type(flags) ~= "number" or flags <= 0 then return nil end

    local names = {}

    for id, token in ipairs(CLASS_BY_ID) do if math.floor(flags / 2 ^ (id - 1)) % 2 == 1 then names[#names + 1] = CLASS_NAMES[token] end end

    return onlyText(names)
end

-- Who a quest is for by race, as "Alliance only" or "Night Elf only", or nil when it has no race limit (or too many to name).
-- Plain arithmetic, so the Skyborne bits past 32 work too.
local function raceText(qid)
    local flags = Q(qid, "requiredRaces")

    if type(flags) ~= "number" or flags <= 0 then return nil end

    local db = qdb(); local keys = db and db.raceKeys

    if type(keys) == "table" and flags == keys.ALL_ALLIANCE then return "Alliance only" end
    if type(keys) == "table" and flags == keys.ALL_HORDE then return "Horde only" end

    local names, seen = {}, {}

    for _, race in ipairs(RACE_BITS) do
        if math.floor(flags / race[1]) % 2 == 1 and not seen[race[2]] then seen[race[2]] = true; names[#names + 1] = race[2] end
    end

    return onlyText(names)
end

-- The profession a quest needs, from Questie: "Blacksmithing only", or with needSkill "needs Blacksmithing 150". nil when Questie can't name it.
local function professionText(qid, needSkill)
    local skill = Q(qid, "requiredSkill")
    local professions = mod("QuestieProfessions")

    if type(skill) ~= "table" or not (professions and professions.GetProfessionName) then return nil end

    local ok, profName = pcall(professions.GetProfessionName, professions, skill[1])

    if not ok or type(profName) ~= "string" or profName == "" then return nil end
    if needSkill then return "needs " .. profName .. ((type(skill[2]) == "number" and skill[2] > 0) and (" " .. skill[2]) or "") end

    return profName .. " only"
end

-- Questie's reason without the "Unavailable:" prefix, in lower case, for looking up
local function briefReason(text)
    if type(text) ~= "string" then return nil end

    local r = text:gsub("^[^:]*:%s*", "")

    return r:lower()
end

-- Questie's brief reason, named more closely where the quest's data says more ("Warrior only", "Blacksmithing only"), or nil
local function namedReason(qid, brief)
    if brief == "class requirement" then return classText(qid) end
    if brief == "race requirement" then return raceText(qid) end
    if brief == "profession missing" then return professionText(qid, false) end
    if brief == "profession skill" then return professionText(qid, true) end
end

-- Why you can never take this quest, whatever you do first (wrong class or race, a profession, another quest
-- replaced it), or nil. A missing earlier quest counts when that one is out of reach too, so a class chain
-- stays out even where only its first quest carries the class. memo keeps answers for one plan.
local function outOfReach(qid, depth, memo)
    if S.testMode or depth > 4 then return nil end
    if memo[qid] ~= nil then return memo[qid] or nil end

    memo[qid] = false

    local why

    if not classOK(qid, select(2, UnitClass("player"))) then why = classText(qid) or "wrong class"
    elseif not raceOK(qid) then why = raceText(qid) or "wrong race"
    elseif not S.IsFlaggedDone(qid) and not S.log[qid] and doable(qid) == false then
        local text = whyNot(qid)
        local brief = briefReason(text)

        if brief and PLAIN[brief] and not PREREQ_REASONS[brief] then why = namedReason(qid, brief) or S.PlainReason(text)
        else
            -- every quest in the group is needed, so one out of reach is enough
            local grp = Q(qid, "preQuestGroup")

            if type(grp) == "table" then
                for _, preQid in ipairs(grp) do if not why and preQid > 0 and not S.IsFlaggedDone(preQid) then why = outOfReach(preQid, depth + 1, memo) end end
            end

            -- any one of the single prerequisites will do, so all of them must be out of reach
            local pre = Q(qid, "preQuestSingle")

            if not why and type(pre) == "table" and #pre > 0 then
                local first, all = nil, true

                for _, preQid in ipairs(pre) do
                    local preWhy = preQid > 0 and not S.IsFlaggedDone(preQid) and outOfReach(preQid, depth + 1, memo)

                    if preWhy then first = first or preWhy else all = false end
                end

                if all then why = first end
            end
        end
    end

    memo[qid] = why or false

    return why
end

-- The first earlier quest this one needs that you haven't done, or nil
local function firstMissing(qid)
    local pre = Q(qid, "preQuestSingle"); local grp = Q(qid, "preQuestGroup")

    for _, set in ipairs({ type(pre) == "table" and pre or {}, type(grp) == "table" and grp or {} }) do
        for _, preQid in ipairs(set) do if preQid > 0 and not S.IsFlaggedDone(preQid) then return preQid end end
    end

    return breadcrumbIn(qid)
end

-- Would Catch-up list this quest under "Not available to you"? The same steps S.CatchupPlan takes: not in your log, and
-- either out of reach, or not above your level, not doable and not waiting on an earlier quest. Pass the same memo for many quests.
function S.CatchupUnavailable(qid, memo, myLevel)
    if S.log[qid] then return false end
    if outOfReach(qid, 0, memo or {}) then return true end
    if (Q(qid, "requiredLevel") or 0) > (myLevel or UnitLevel("player") or 0) then return false end

    return not doable(qid) and firstMissing(qid) == nil
end

---------------------------------------------------------------------------
-- Quest chains: every step, also those in another zone, those you've done and those nobody has done yet
---------------------------------------------------------------------------
-- Which quests need a quest first: { [qid] = { qid, ... } }. Questie only says it the other way round, so its quests are
-- all read once, a few milliseconds per frame. nil until that's done.
local leadsTo, reading

-- Calls fn for each earlier quest Questie names under these fields
local function eachEarlier(qid, fields, fn)
    for _, field in ipairs(fields) do
        local pre = Q(qid, field)

        for _, preQid in ipairs(type(pre) == "table" and pre or {}) do if preQid > 0 then fn(preQid, field) end end
    end
end

local EARLIER = { "preQuestSingle", "preQuestGroup" }

-- Starts reading which quest leads to which
local function readLeads()
    local db = qdb()

    if leadsTo or reading or not (db and type(db.QuestPointers) == "table") then return end

    local ids, found, at = {}, {}, 0

    for qid in pairs(db.QuestPointers) do ids[#ids + 1] = qid end

    if #ids == 0 then return end

    table.sort(ids)

    reading = true

    -- One frame's worth
    local function slice()
        local stop = clock() + QUIET_SLICE

        repeat
            at = at + 1

            local seen = {}

            eachEarlier(ids[at], EARLIER, function(preQid)
                if seen[preQid] then return end

                seen[preQid] = true; found[preQid] = found[preQid] or {}

                table.insert(found[preQid], ids[at])
            end)
        until at >= #ids or clock() > stop

        if at < #ids then C_Timer.After(0, slice) return end

        leadsTo, reading = found, nil

        for _, c in pairs(cache) do c.chains = nil end

        S.Safe("window", S.UI_Update)
    end

    C_Timer.After(0, slice)
end

-- The earlier quests a quest needs: all of preQuestGroup and one of preQuestSingle. Of those it's the one you've done, else
-- the one in your log, one a partner did or holds, or one you could still take. And a breadcrumb, when you have it or did it.
local function earlierOf(qid, snap, reach)
    local out, best, rank = {}, nil, nil

    eachEarlier(qid, EARLIER, function(preQid, field)
        if not Q(preQid, "name") then return end     -- one Questie doesn't have
        if field == "preQuestGroup" then out[#out + 1] = preQid return end

        local r = S.IsFlaggedDone(preQid) and 1 or S.log[preQid] and 2 or snap.completed and snap.completed[preQid] and 3 or snap.log and snap.log[preQid] and 4
            or not outOfReach(preQid, 0, reach) and 5 or 6

        if not rank or r < rank then best, rank = preQid, r end
    end)

    if best then table.insert(out, 1, best) end

    local crumb = breadcrumbIn(qid)

    eachEarlier(qid, { "breadcrumbs" }, function(id) if not crumb and S.IsFlaggedDone(id) then crumb = id end end)

    if crumb and Q(crumb, "name") then out[#out + 1] = crumb end

    return out
end

-- The whole chain a quest is part of, in order: { at = its own place, { qid, name, level, qlevel, zone, canTake }, ... }, or nil when
-- it stands alone. First what it needs, then what it leads to. Steps you can never take are left out.
-- partner: whose quests decide between two ways in, or nil. follow: quests known to come after it.
function S.CatchupChain(partner, qid, follow)
    if not S.HasQuestie() then return nil end

    readLeads()

    local c = partner and cache[partner]
    local known = c and c.chains and c.chains[qid]

    if known ~= nil then return known or nil end

    local snap = partner and snapOf(partner) or {}
    local reach, steps = {}, {}
    local seen, added, followed = {}, {}, { [qid] = true }
    local myLevel = UnitLevel("player") or 0

    -- Adds a step
    local function add(id)
        local level = Q(id, "requiredLevel") or 0

        added[id] = true
        steps[#steps + 1] = { qid = id, name = name(id), level = level, qlevel = Q(id, "questLevel") or 0, zone = zoneName(id),
            canTake = level <= myLevel and not S.log[id] and not S.IsFlaggedDone(id) and doable(id) or false }
    end

    -- Adds what a quest needs first, and then the quest
    local function before(id, hops)
        if seen[id] or hops > 40 then return end

        seen[id] = true

        for _, preQid in ipairs(earlierOf(id, snap, reach)) do before(preQid, hops + 1) end

        add(id)
    end

    -- Adds what a quest leads to
    local function after(id, hops)
        local leads, nexts = { unpack(leadsTo and leadsTo[id] or {}) }, {}
        local target = (S.log[id] or S.IsFlaggedDone(id)) and Q(id, "breadcrumbForQuestId")

        if target and target > 0 and Q(target, "name") then leads[#leads + 1] = target end

        for _, nextQid in ipairs(leads) do
            if not followed[nextQid] and (S.IsFlaggedDone(nextQid) or S.log[nextQid] or not outOfReach(nextQid, 0, reach)) then
                nexts[#nexts + 1] = nextQid
            end
        end

        for _, nextQid in ipairs(nexts) do
            if not seen[nextQid] then
                seen[nextQid] = true

                -- what else it needs comes before it
                eachEarlier(nextQid, { "preQuestGroup" }, function(preQid) if Q(preQid, "name") then before(preQid, 0) end end)

                add(nextQid)
            end

            -- also for one that's here already because another step needs it
            if not followed[nextQid] and added[nextQid] and hops < 40 then followed[nextQid] = true; after(nextQid, hops + 1) end
        end
    end

    before(qid, 0)

    steps.at = #steps

    after(qid, 0)

    -- while Questie's quests are still being read
    for _, item in ipairs(follow or {}) do if not seen[item.qid] then seen[item.qid] = true; add(item.qid) end end

    local chain = #steps > 1 and steps or false

    if c then c.chains = c.chains or {}; c.chains[qid] = chain end

    return chain or nil
end

-- What the groups of a list are called
local GROUP_TITLES = { ready = "You can pick these up", inlog = "In your log", locked = "Needs another quest first", level = "Your level is too low", other = "Not available to you" }

-- Fills in where you are with a quest on a list: item.state, item.why in words, and for a locked one what it waits for
local function fillState(item, zone, reach)
    local qid = item.qid

    if S.log[qid] then item.state = "inlog"; item.why = S.log[qid].complete and "ready to turn in" or "in your log" return end

    -- a quest you can never take says so even when it's above your level
    local never = outOfReach(qid, 0, reach)

    if never then item.state = "other"; item.why = never return end
    if item.level > (UnitLevel("player") or 0) then item.state = "level"; item.why = "Requires: level " .. item.level return end
    if doable(qid) then item.state = "ready" return end

    local missing = firstMissing(qid)

    if not missing then item.state = "other"; item.why = S.PlainReason((whyNot(qid))) return end

    item.state = "locked"; item.after = name(missing); item.afterId = missing
    item.afterZone = zoneName(missing)
    item.afterInLog = S.log[missing] ~= nil
    item.why = "Requires: " .. item.after .. (item.afterInLog and " (in your log)" or item.afterZone and item.afterZone ~= zone and " (" .. item.afterZone .. ")" or "")
end

-- Why you can't take a quest, and the quest it waits for if it's that; nil when you can, have it or did it
function S.CatchupWhy(qid)
    if not S.HasQuestie() or S.IsFlaggedDone(qid) then return nil end

    local item = { qid = qid, level = Q(qid, "requiredLevel") or 0 }

    fillState(item, zoneName(qid), {})

    if item.state ~= "inlog" then return item.why, item.afterId end
end

-- How many quests the list leaves out because they're low-level for you
function S.CatchupLowLevel(partner) return S.CatchupZones(partner) and cache[partner] and cache[partner].low or 0 end

-- The quests you've hidden that these partners did: items like the ones in a plan, by name
function S.CatchupHidden(partner)
    local c = S.CatchupZones(partner) and cache[partner]

    if not c or #c.hidden == 0 then return {} end

    if not c.hiddenItems then
        c.hiddenItems = {}

        for i, qid in ipairs(c.hidden) do
            local item = { qid = qid, name = name(qid), level = Q(qid, "requiredLevel") or 0, qlevel = Q(qid, "questLevel") or 0, zone = zoneName(qid), hidden = true }

            fillState(item, item.zone, {})

            c.hiddenItems[i] = item
        end

        table.sort(c.hiddenItems, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.qid < b.qid end)
    end

    return c.hiddenItems
end

-- The catch-up plan for one zone: the partner's quests you haven't done, sorted into groups
function S.CatchupPlan(partner, zoneKey)
    local zones = S.CatchupZones(partner)

    if not zones then return nil end
    if zoneKey == S.ALL_ZONES then return S.CatchupOverview(partner) end

    local c = cache[partner]
    local known = c and c.plans[zoneKey]

    if known then return known end

    local zone

    for _, z in ipairs(zones) do if z.key == zoneKey then zone = z end end

    if not zone then return nil end

    local snap = snapOf(partner)
    local zoneKeyName = zone.name
    local items = {}
    local reach = {}

    for _, qid in ipairs(zone.quests) do
        breathe()

        local item = { qid = qid, name = name(qid), level = Q(qid, "requiredLevel") or 0, qlevel = Q(qid, "questLevel") or 0 }

        item.giver = spot(Q(qid, "startedBy")); item.turnin = spot(Q(qid, "finishedBy"))
        item.theirs = snap.completed[qid] and "done" or (snap.log[qid] and "log") or nil

        fillState(item, zoneKeyName, reach)

        items[#items + 1] = item
    end

    table.sort(items, function(a, b)
        if STATE_ORDER[a.state] ~= STATE_ORDER[b.state] then return STATE_ORDER[a.state] < STATE_ORDER[b.state] end
        if a.level ~= b.level then return a.level < b.level end
        if a.qlevel ~= b.qlevel then return a.qlevel < b.qlevel end

        return a.name < b.name
    end)

    -- locked quests: after their prerequisite when it is in the same list
    local pos = {}

    for i, item in ipairs(items) do pos[item.qid] = i end

    local ordered, placed = {}, {}

    -- Puts a quest after the quest it follows, so chains read in order
    local function place(item, depth)
        if placed[item.qid] or depth > 8 then return end
        if item.afterId and pos[item.afterId] then place(items[pos[item.afterId]], depth + 1) end

        placed[item.qid] = true; ordered[#ordered + 1] = item
    end

    for _, item in ipairs(items) do place(item, 0) end

    -- chains: a quest that waits for another one in this list, whatever your level, hangs off that quest instead of
    -- taking its own row; the prerequisite gets it.chain = { next, next, ... } in order
    local byId, waitsFor = {}, {}

    for _, item in ipairs(ordered) do byId[item.qid] = item end
    for _, item in ipairs(ordered) do
        if item.state == "locked" or item.state == "level" then
            local up, hops = item.afterId or firstMissing(item.qid), 0

            -- past the steps in another zone, or that no partner did
            while up and not byId[up] and hops < 40 do up = firstMissing(up); hops = hops + 1 end

            waitsFor[item] = up and byId[up] and byId[up].state ~= "other" and byId[up] or nil
        end
    end

    for _, item in ipairs(ordered) do
        -- walk up to the first quest that stands on its own
        local root, hops = waitsFor[item], 0

        while root and waitsFor[root] and hops < 40 do root = waitsFor[root]; hops = hops + 1 end

        if root and hops < 40 then root.chain = root.chain or {}; root.chain[#root.chain + 1] = item; item.under = root end
    end

    local groups = {}

    for _, key in ipairs({ "ready", "inlog", "locked", "level", "other" }) do
        local g = { key = key, title = GROUP_TITLES[key], items = {} }

        for _, item in ipairs(ordered) do if item.state == key and not item.under then g.items[#g.items + 1] = item end end

        if #g.items > 0 then groups[#groups + 1] = g end
    end

    local plan = { zone = zone, groups = groups, ordered = ordered, total = #items }

    if c then c.plans[zoneKey] = plan end

    return plan
end

-- Where to do a quest's objectives: the middle of the spawns of its first mob, object or item source,
-- in this zone when there are spawns here. nil = Questie doesn't know (the step still shows, no arrow).
local function centroid(spawns, wantMap)
    if type(spawns) ~= "table" then return nil end

    local best

    for area, list in pairs(spawns) do
        if type(list) == "table" and type(list[1]) == "table" and (list[1][1] or 0) > 0 then
            local map = uiMapFor(area)

            if not best or (map == wantMap and best.map ~= wantMap) then best = { area = area, list = list, map = map } end
        end
    end

    if not (best and best.map) then return inDungeon(spawns) end

    local sx, sy, n = 0, 0, 0

    for i, pt in ipairs(best.list) do
        if i > 40 then break end
        if type(pt) == "table" and pt[1] and pt[1] > 0 then sx, sy, n = sx + pt[1], sy + pt[2], n + 1 end
    end

    if n == 0 then return nil end

    return { map = best.map, x = sx / n, y = sy / n }
end

-- Questie's own normalised objective list for a quest (monsters, objects, items, kill credit, explore
-- events), plus the raw fields it builds from. Missing pieces just come back empty.
local function objectiveData(qid)
    local db = qdb()

    if db and db.GetQuest then
        local ok, q = pcall(db.GetQuest, qid)

        if ok and type(q) == "table" then
            local list = {}

            for _, o in ipairs(type(q.ObjectiveData) == "table" and q.ObjectiveData or {}) do if type(o) == "table" then list[#list + 1] = o end end

            if type(q.SpecialObjectives) == "table" then for _, o in pairs(q.SpecialObjectives) do if type(o) == "table" then list[#list + 1] = o end end end
            if #list > 0 then return list end
        end
    end

    -- older Questie: read the raw fields
    local list = {}
    local o = Q(qid, "objectives")

    if type(o) == "table" then
        for _, c in ipairs(type(o[1]) == "table" and o[1] or {}) do list[#list + 1] = { Type = "monster", Id = c[1], Text = c[2] } end
        for _, c in ipairs(type(o[2]) == "table" and o[2] or {}) do list[#list + 1] = { Type = "object", Id = c[1], Text = c[2] } end
        for _, c in ipairs(type(o[3]) == "table" and o[3] or {}) do list[#list + 1] = { Type = "item", Id = c[1], Text = c[2] } end
        for _, c in ipairs(type(o[5]) == "table" and o[5] or {}) do list[#list + 1] = { Type = "killcredit", IdList = c[1], Text = c[3] } end

        if type(o[6]) == "table" and next(o[6]) then list[#list + 1] = { Type = "spell" } end
        if type(o[4]) == "table" and o[4][1] then list[#list + 1] = { Type = "reputation" } end
    end

    local te = Q(qid, "triggerEnd")

    if type(te) == "table" then list[#list + 1] = { Type = "event", Text = te[1], Coordinates = te[2] } end

    local src = Q(qid, "requiredSourceItems")

    if type(src) == "table" then for _, id in ipairs(src) do list[#list + 1] = { Type = "item", Id = id } end end

    return list
end

-- Something to do between pick-up and turn-in? Questie's data first; for quests it has no objectives
-- for (common in Forever's own zones), a quest handed in to the same NPC that gave it almost always has.
local function hasObjectives(qid, item)
    if #objectiveData(qid) > 0 then return true end
    if item and item.giver and item.turnin and item.giver.name == item.turnin.name then return true end

    return false
end

-- Where an item drops: the spawns of the mobs and objects that carry it
local function itemSpawns(id)
    local db = qdb()

    if not (db and db.QueryItemSingle) then return {} end

    local out = {}
    local ok, drops = pcall(db.QueryItemSingle, id, "npcDrops")

    if ok and type(drops) == "table" then for i = 1, math.min(3, #drops) do out[#out + 1] = NPC(drops[i], "spawns") end end

    local ok2, odrops = pcall(db.QueryItemSingle, id, "objectDrops")

    if ok2 and type(odrops) == "table" then for i = 1, math.min(3, #odrops) do out[#out + 1] = OBJ(odrops[i], "spawns") end end

    return out
end

-- Where to do it, and what the first objective says. finished: the numbers of the objectives to leave out, or nil.
local function objSpot(qid, wantMap, finished)
    local text, inside

    for i, o in ipairs(objectiveData(qid)) do
        local cands, skip = {}, finished and finished[i]

        text = text or not skip and o.Text or nil

        if skip then cands = {}
        elseif o.Type == "monster" and o.Id then cands[1] = NPC(o.Id, "spawns")
        elseif o.Type == "object" and o.Id then cands[1] = OBJ(o.Id, "spawns")
        elseif o.Type == "item" and o.Id then cands = itemSpawns(o.Id)
        elseif o.Type == "killcredit" and type(o.IdList) == "table" then for i = 1, math.min(3, #o.IdList) do cands[#cands + 1] = NPC(o.IdList[i], "spawns") end
        elseif o.Type == "event" then cands[1] = o.Coordinates end
        for _, candidate in ipairs(cands) do
            local c = centroid(candidate, wantMap)

            if c then c.text = o.Text or text end
            if c and not c.dungeon then return c end

            inside = inside or c
        end
    end

    -- only in a dungeon, or Questie doesn't know where and it's a dungeon's quest
    inside = inside or entrance(zoneOf(qid))

    if inside then inside.text = inside.text or text; return inside end

    return text and { text = text } or nil
end

-- Catch-up order: "theirs" (the order your partner finished them) or "route" (shortest walk).
-- Several partners at once: always the shortest, they didn't do them in one order.
function S.CatchupOrder(who) return several(who) and "route" or S.Opt("catchupOrder", "route") end

-- Has this quest been replaced by one you've done? Questie then counts it as done for the quests that need it.
-- completed: a partner's finished quests, to ask it for them.
local function replacedByDone(qid, completed)
    local others = Q(qid, "exclusiveTo")

    if type(others) == "table" then for _, other in ipairs(others) do if completed and completed[other] or not completed and S.IsFlaggedDone(other) then return true end end end

    return false
end

-- The earlier quests a locked quest still waits for: `any` = one of these will do, `all` = every one of these is needed
-- (Questie's rules: preQuestSingle and preQuestGroup, and a breadcrumb in your log). nil for the ones you've done.
local function waitsFor(qid)
    local pre, grp = Q(qid, "preQuestSingle"), Q(qid, "preQuestGroup")
    local any, all

    if type(pre) == "table" and #pre > 0 then
        any = {}

        for _, preQid in ipairs(pre) do
            if S.IsFlaggedDone(preQid) then any = nil; break end

            any[#any + 1] = preQid
        end
    end

    if type(grp) == "table" then
        for _, entry in ipairs(grp) do
            local preQid = math.abs(entry)

            if not S.IsFlaggedDone(preQid) and not (entry > 0 and replacedByDone(preQid)) then all = all or {}; all[#all + 1] = preQid end
        end
    end

    local crumb = breadcrumbIn(qid)

    if crumb then all = all or {}; all[#all + 1] = crumb end

    return any, all
end

-- A quest in your log that isn't in this zone's list (another zone's, or one your partner skipped) but is handed in on this
-- map with nothing left to do elsewhere: the plan's item for it, else nil. In a path through every zone any map will do.
local function logItem(qid, wantMap, anywhere)
    local entry = S.log[qid]
    local turnin = entry and (wantMap or anywhere) and spot(Q(qid, "finishedBy"))

    if not turnin or not turnin.map or (turnin.map ~= wantMap and not anywhere) then return nil end

    local item = { qid = qid, name = name(qid), state = "inlog", giver = spot(Q(qid, "startedBy")), turnin = turnin }

    if anywhere then item.level, item.qlevel = Q(qid, "requiredLevel") or 0, Q(qid, "questLevel") or 0; return item end
    if entry.complete or not hasObjectives(qid, item) then return item end

    local objective = objSpot(qid, wantMap)

    if objective and objective.map and objective.map ~= wantMap then return nil end

    return item
end

-- The quests a path hands in, as { [qid] = the ones it needs handed in first }, and the plan items for quests that only come
-- from your log. Starts with what's open now and adds what that opens up, until nothing more does.
local function openedUp(plan, wantMap)
    local needs, held, tried, waiting = {}, {}, {}, {}

    for _, item in ipairs(plan.ordered) do
        if item.state == "ready" or item.state == "inlog" then needs[item.qid] = {}
        elseif item.state == "locked" then
            local any, all = waitsFor(item.qid)

            -- waiting on neither: something else than a quest keeps it closed
            if any or all then waiting[#waiting + 1] = { qid = item.qid, any = any, all = all } end
        end
    end

    -- Does the path hand this quest in, as far as we know now?
    local function handsIn(qid)
        if not needs[qid] and not tried[qid] then
            tried[qid] = true

            local item = logItem(qid, wantMap, plan.maps ~= nil)

            if item then held[#held + 1] = item; needs[qid] = {} end
        end

        return needs[qid] ~= nil
    end

    -- What has to be handed in before this one opens, or nil when the path doesn't get there
    local function opens(w)
        local first = {}

        for _, preQid in ipairs(w.any or {}) do if #first == 0 and handsIn(preQid) then first[1] = preQid end end

        if w.any and #first == 0 then return nil end

        for _, preQid in ipairs(w.all or {}) do
            if not handsIn(preQid) then return nil end

            first[#first + 1] = preQid
        end

        return first
    end

    local more = true

    while more do
        more = false

        for _, w in ipairs(waiting) do
            breathe()

            if not needs[w.qid] then
                needs[w.qid] = opens(w)
                more = more or needs[w.qid] ~= nil
            end
        end
    end

    return needs, held
end

-- Has this quest something to do, and where: hasObjectives and objSpot, remembered for the paths through every zone, which ask
-- for the same thousand quests again at each new zone
local objectives = {}

local function objectiveOf(qid, item, wantMap, remember)
    if not remember then return hasObjectives(qid, item), objSpot(qid, wantMap) end

    local known = objectives[qid] or { has = hasObjectives(qid, item), spot = objSpot(qid, wantMap) }

    -- nothing found isn't remembered: Questie may still be loading
    if known.has then objectives[qid] = known end

    return known.has, known.spot
end

-- What's still to do for a quest in your log, before you can hand it in: { name = the first objective that isn't finished, map =, x =,
-- y = }, without a place when Questie doesn't know one. nil when there's nothing left but handing it in.
function S.QuestGoal(qid, wantMap)
    local quest = S.log[qid]

    if not quest or quest.complete then return nil end

    local text, finished = nil, {}

    local list = S.ObjectiveList(qid, quest.index)

    for i, objective in ipairs(list) do
        if objective.finished then finished[i] = true else text = text or objective.text end
    end

    if not text and (#list > 0 or not hasObjectives(qid)) then return nil end

    if not wantMap then local zone = zoneOf(qid); wantMap = zone and uiMapFor(zone) end

    local where = objSpot(qid, wantMap, finished) or objSpot(qid, wantMap) or {}

    return { name = text or where.text or "Its objectives", map = where.map, x = where.x, y = where.y, dungeon = where.dungeon }
end

-- What Questie focuses a quest with, and its settings for this character; nil when it can't
local function focusing()
    local tracker = mod("TrackerUtils")
    local char = type(Questie) == "table" and Questie.db and Questie.db.char

    if tracker and tracker.FocusQuest and tracker.UnFocus and type(char) == "table" then return tracker, char end
end

-- Can Questie focus this quest? Only one in your log.
function S.CanFocus(qid) return S.log[qid] ~= nil and focusing() ~= nil end

-- Is it the one Questie has in focus?
function S.InFocus(qid)
    local _, char = focusing()

    return char ~= nil and char.TrackerFocus == qid
end

-- Puts a quest in focus in Questie, as the button in its tracker does: its map shows every place to do that quest and the others fade.
-- The arrow goes to what's left to do. Once more takes it out of focus, and the arrow goes back to your path.
function S.FocusQuest(qid)
    local tracker, char = focusing()

    if not tracker then return end

    local on = char.TrackerFocus ~= qid
    local ok, taken = pcall(on and tracker.FocusQuest or tracker.UnFocus, tracker, qid)

    if not ok or on and not taken then msg("Questie can't focus this quest: it doesn't know where to do it.") return end

    local icons, list = mod("MapIconVisibility"), mod("QuestieTracker")

    if icons and icons.ToggleQuestNotes then pcall(icons.ToggleQuestNotes, not on) end
    if list and list.QueueUpdate then pcall(list.QueueUpdate) end

    if on then
        local goal = S.QuestGoal(qid) or S.QuestLocations(qid).turnin or {}

        S.SetWaypoint({ kind = S.log[qid].complete and "turnin" or "do", qid = qid, quest = S.QuestName(qid), npc = goal.name, map = goal.map, x = goal.x, y = goal.y })
    else S.SetWaypoint(QuestiesBestiesDB.path and S.steps[S.CurrentIndex()] or nil) end

    S.UI_Update()
end

-- Turn the plan into stops: pick up, do (when it has objectives), turn in. A locked quest is only in when the path hands in
-- what it needs first (q.needs); the locked ones that stay out are the third result. plan.maps (a plan of every zone) says
-- which map each quest's zone has.
local function buildStops(plan, wantMap)
    local stops, byQ, left = {}, {}, {}
    local needs, held = openedUp(plan, wantMap)

    -- Adds a quest's stops
    local function add(item)
        local q = { it = item, needs = needs[item.qid] }
        local inLog = S.log[item.qid]
        local has, where = objectiveOf(item.qid, item, plan.maps and plan.maps[item.qid] or wantMap, plan.maps ~= nil)

        if not inLog then q.pick = { kind = "pickup", it = item, sp = item.giver, q = q } end
        if has and not (inLog and inLog.complete) then q.doit = { kind = "do", it = item, sp = where, q = q } end

        q.turn = { kind = "turnin", it = item, sp = item.turnin, q = q }
        byQ[item.qid] = q
        stops[#stops + 1] = q
    end

    for _, item in ipairs(plan.ordered) do
        breathe()

        if needs[item.qid] then add(item)
        elseif item.state == "locked" then left[#left + 1] = item end
    end

    for _, item in ipairs(held) do add(item) end

    return stops, byQ, left
end

-- Turns one planned stop (pick up, do, turn in) into a Path step
local function emitOne(leg, s)
    local item = s.it
    local step = { kind = s.kind, qid = item.qid, quest = item.name, npc = s.sp and s.sp.name or nil }

    if s.sp and s.sp.map and s.sp.x then step.map, step.x, step.y = s.sp.map, s.sp.x, s.sp.y end
    if s.sp and s.sp.dungeon then step.place = S.CatchupZoneName(s.sp.dungeon) end
    if s.kind == "deliver" then
        step.npc = (s.sp and s.sp.name or "?") .. " >> " .. (s.after and s.after.name or "?")

        if s.after and s.after.map and s.after.x then step.tmap, step.tx, step.ty = s.after.map, s.after.x, s.after.y end
    elseif s.kind == "do" then step.npc = s.sp and s.sp.text or nil
    end

    leg.steps[#leg.steps + 1] = step
end

-- Stops in order -> path steps. A pick-up followed straight away by that quest's turn-in (nothing to do
-- in between, like a delivery) becomes one PICK TURN step that walks you from giver to turn-in NPC.
local function emitAll(leg, seq)
    local i = 1

    while i <= #seq do
        local s, nx = seq[i], seq[i + 1]

        if s.kind == "pickup" and nx and nx.kind == "turnin" and nx.q == s.q and s.sp and nx.sp then
            emitOne(leg, { kind = "deliver", it = s.it, sp = s.sp, after = nx.sp }); i = i + 2
        else
            emitOne(leg, s); i = i + 1
        end
    end
end

-- Rough distance between two points, with other maps counted as far away
local function dist(a, b)
    if not (a and b and a.map and b.map and a.x and b.x) then return 500 end
    if a.map ~= b.map then return 1000 end

    local dx, dy = a.x - b.x, a.y - b.y

    return math.sqrt(dx * dx + dy * dy)
end

-- Can this stop be done yet? Turn-ins wait for the quest's objectives, follow-ups for the quests they need
local function canDo(s, byQ, done)
    local q = s.q

    if s.kind == "pickup" then
        for _, preQid in ipairs(q.needs) do if not done[byQ[preQid].turn] then return false end end

        return true
    end

    return (not q.pick or done[q.pick]) and (s.kind == "do" or not q.doit or done[q.doit]) or false
end

-- Shortest walk: always the nearest stop you're allowed to do next (pick up before doing before turning in,
-- and a locked quest only after the quests it needs are turned in). only: is this stop part of the path? (nil: all are)
local function routeOrder(leg, stops, byQ, here, only)
    local list, done = {}, {}

    for _, stop in ipairs(stops) do for _, k in ipairs({ "pick", "doit", "turn" }) do if stop[k] and (not only or only(stop[k])) then list[#list + 1] = stop[k] end end end

    local seq = {}
    local cur = here
    local order = { pickup = 1, ["do"] = 2, turnin = 3 }

    while true do
        local best, bd

        for _, s in ipairs(list) do
            if not done[s] and canDo(s, byQ, done) then
                local d = dist(cur, s.sp)

                if not best or d < bd - 0.01 or (math.abs(d - bd) <= 0.01 and order[s.kind] < order[best.kind]) then best, bd = s, d end
            end
        end

        if not best then break end

        done[best] = true; seq[#seq + 1] = best

        if best.sp and best.sp.x then cur = best.sp end
    end

    emitAll(leg, seq)
end

-- Their order: quests in the order your partner finished them. Pick-ups from the same quest giver are
-- grabbed together; a quest that needs another one waits for it. Returns the stops in that order.
local function theirOrder(stops, byQ, rank)
    local seq = {}

    for _, stop in ipairs(stops) do seq[#seq + 1] = stop end

    table.sort(seq, function(a, b)
        local ra, rb = rank[a.it.qid], rank[b.it.qid]

        if ra and rb then return ra < rb end
        if ra or rb then return ra ~= nil end

        return a.it.qid < b.it.qid
    end)

    local emitted, out = {}, {}

    local function put(s) if s and not emitted[s] then emitted[s] = true; out[#out + 1] = s end end

    -- Adds a quest's stops in the partner's order, with any prerequisite first
    local function doQuest(q)
        if emitted[q] then return end

        emitted[q] = true

        for _, preQid in ipairs(q.needs) do doQuest(byQ[preQid]) end

        if q.pick and not emitted[q.pick] then
            put(q.pick)

            -- grab everything else this quest giver has for you while you're there
            for _, o in ipairs(seq) do
                if o.pick and not emitted[o.pick] and o.it.state == "ready" and o.pick.sp and q.pick.sp and o.pick.sp.name == q.pick.sp.name then put(o.pick) end
            end
        end

        put(q.doit); put(q.turn)
    end

    for _, q in ipairs(seq) do doQuest(q); breathe() end

    return out
end

-- Puts a leg's steps in the order you chose: your partner's, or the shortest walk from where you are. Second: is it theirs?
local function orderSteps(leg, stops, byQ, partner, quiet, only)
    local snap = snapOf(partner)
    local ranked = snap and snap.ordered and snap.rank

    if S.CatchupOrder(partner) == "theirs" then
        if ranked then
            local seq, done = {}, {}

            for _, stop in ipairs(theirOrder(stops, byQ, ranked)) do
                if not only or only(stop) and canDo(stop, byQ, done) then done[stop] = true; seq[#seq + 1] = stop end
            end

            emitAll(leg, seq)

            return "in " .. S.PartnerLabel(partner) .. "'s order"
        end

        if not quiet then msg(S.PartnerLabel(partner) .. "'s version doesn't send the order they did quests in. Using the shortest route instead.") end
    end

    local m, x, y

    if S.PlayerPos then m, x, y = S.PlayerPos() end

    routeOrder(leg, stops, byQ, m and { map = m, x = x, y = y } or nil, only)

    return "shortest route"
end

-- Is this quest one you can do now: in your log, or there to pick up?
local function openNow(qid, myLevel)
    return S.log[qid] ~= nil or ((Q(qid, "requiredLevel") or 0) <= myLevel and doable(qid) == true)
end

-- Where to begin for a locked quest: up its chain to the first quest you can do now, the partner's own (theirs) before others.
-- nil when nothing on the way is open.
local function firstOpen(qid, theirs, myLevel, seen)
    local any, all = waitsFor(qid)

    for _, wanted in ipairs({ true, false }) do
        for _, set in ipairs({ any or {}, all or {} }) do
            for _, preQid in ipairs(set) do
                if not seen[preQid] and (theirs[preQid] ~= nil) == wanted then
                    seen[preQid] = true

                    if openNow(preQid, myLevel) then return preQid end

                    local first = firstOpen(preQid, theirs, myLevel, seen)

                    if first then return first end
                end
            end
        end
    end
end

-- The quest most of the left-out quests wait for, as "Name" and ", in Zone" (empty when that's this zone), or nil
local function firstFor(left, partner, hereName)
    local snap = snapOf(partner)
    local theirs = snap and snap.completed or {}
    local myLevel = UnitLevel("player") or 0
    local count = {}
    local best, bestScore

    for _, item in ipairs(left) do
        local first = firstOpen(item.qid, theirs, myLevel, {})

        if first then
            count[first] = (count[first] or 0) + 1

            -- one your partner did comes before one they skipped
            local score = count[first] + (theirs[first] and 1000 or 0)

            if not best or score > bestScore then best, bestScore = first, score end
        end
    end

    if not best then return nil end

    local zone = zoneName(best)

    return name(best), (zone and zone ~= hereName) and (", in " .. zone) or ""
end

-- The zone with the most to do now, for chat and shorter for the Path card, or nil. hereKey: the zone you just did; here: what's
-- left to do there comes first.
local function nextZone(partner, hereKey, here)
    local myLevel = UnitLevel("player") or 0
    local best, bestNear, bestCount

    for _, zone in ipairs(S.CatchupZones(partner) or {}) do
        local near, count = 0, 0

        for _, qid in ipairs((zone.key ~= hereKey or here) and zone.quests or {}) do
            if openNow(qid, myLevel) then
                local level = Q(qid, "questLevel") or 0

                count = count + 1

                -- quests far under your level don't make a zone the next one, unless there's nothing else
                if level <= 0 or level > myLevel - 10 then near = near + 1 end
            end
        end

        if count > 0 and zone.key == hereKey then
            local text = ("%d more quest%s you can do now in %s"):format(count, count == 1 and "" or "s", zone.name)

            return text .. ".", text
        end

        if count > 0 and (not best or near > bestNear or (near == bestNear and count > bestCount)) then best, bestNear, bestCount = zone, near, count end
    end

    if not best then return nil end

    local todo = ("%s, %d quest%s you can do now"):format(best.name, bestCount, bestCount == 1 and "" or "s")

    return "Next zone: " .. todo .. ".", "Next: " .. todo
end

-- What comes after a finished catch-up path, for chat and shorter for the Path card: quests that opened up in this zone since,
-- else the quest the rest of it waits for, else the zone with the most to do now. nil = nothing.
local function whatNext(partner, zoneKey, hereName)
    local plan = S.CatchupPlan(partner, zoneKey)

    if plan then
        local stops, _, left = buildStops(plan, plan.zone.map)
        local walked, opened = {}, 0

        for _, step in ipairs(S.steps) do if step.qid then walked[step.qid] = true end end
        for _, q in ipairs(stops) do if not walked[q.it.qid] then opened = opened + 1 end end

        if opened > 0 then
            local text = ("%d more quest%s opened up in %s"):format(opened, opened == 1 and "" or "s", hereName)

            return text .. ".", text
        end

        local first, where = firstFor(left, partner, hereName)

        if first then return ("More in %s needs %s first%s."):format(hereName, first, where), "Next: " .. first .. where end
    end

    return nextZone(partner, zoneKey)
end

-- Where to go when the catch-up path is finished: a line for chat and a shorter one for the Path card, or nil. Worked out once,
-- until your quests or your partner's change.
function S.CatchupNext()
    local catchup = QuestiesBestiesDB.catchup

    if not catchup or not S.HasQuestie() then return nil end

    S.CatchupZones(catchup.who)

    local c = cache[catchup.who]

    if not c then return nil end

    -- a path through every zone has no next zone: only what the quests that stayed out wait for
    if catchup.zone == S.ALL_ZONES then
        local first, where

        if c.all then first, where = firstFor(c.all.left, catchup.who) end
        if not first then return nil end

        return "The rest needs " .. first .. " first" .. where .. ".", "Next: " .. first .. where
    end

    if catchup.zone == S.PICKED then
        local here

        -- one quest: what you do next is up to you
        if not (catchup.pick and catchup.pick.map) then return nil end

        for _, zone in ipairs(c.zones) do if (zone.map or -zone.key) == catchup.pick.map then here = here or zone.key end end

        if not c.after then c.after = { nextZone(catchup.who, here, true) } end

        return c.after[1], c.after[2]
    end

    if not c.after then c.after = { whatNext(catchup.who, catchup.zone, catchup.name) } end

    return c.after[1], c.after[2]
end

---------------------------------------------------------------------------
-- All zones: one path through every zone in the list. Stops are walked zone by zone: do everything you can do on one map,
-- then go to the nearest one with something to do. It's worked out in slices (see breathe) and again
-- each time you move on to the next zone, so quests that opened up and levels you gained count.
---------------------------------------------------------------------------

-- Quests this far above your level wait until nothing else is left
local HARD = 5

-- Quests this far under it don't make a zone worth the trip
local EASY = 10

-- A quest this far above the level it needs only has a level on paper: a crafting writ is level 60 and can be done at 10
local ON_PAPER = 25

-- The zones a trip is measured to at most, one a frame
local MEASURED = 8

-- What runs now: { co =, text = for the Path tab, show = is it for the path you're on or asked for?, going = are you on it already?,
-- list = whose list on the Catch-up tab it's for }
local job

-- Travel times from Shortest Path Forever: trips[where from][map] = seconds, or false when it knows no way
local trips = {}

-- The leg you're on in a path through every zone, by number
local legNow

-- Shortest Path Forever's functions for other add-ons, when it's there
local function travel()
    local addon = rawget(_G, "ShortestPathForever")
    local api = type(addon) == "table" and addon.API

    if type(api) == "table" and api.Estimate and api.Navigate and api.CurrentStop and api.Cancel and api.Active then return api end
end

-- Runs one slice of a job, and the next one a frame later
local function work(mine)
    if job ~= mine then return end

    sliceEnd = clock() + (mine.show and not mine.going and SLICE or QUIET_SLICE)

    local ok, err = coroutine.resume(mine.co)

    sliceEnd = nil

    if ok and coroutine.status(mine.co) ~= "dead" then C_Timer.After(0, function() work(mine) end) return end
    if job == mine then job = nil end
    if not ok then S.Safe("the path through every zone", error, err, 0) end

    S.Safe("window", S.UI_Update)
end

-- Starts a job in place of the one running
local function runJob(fn, show, going)
    local mine = { co = coroutine.create(fn), text = "Working out the path", show = show, going = going }

    job = mine

    C_Timer.After(0, function() work(mine) end)
end

-- Calls fn from a job without slicing it: it may run through pcall, which a job can't be paused in
local function whole(fn, ...)
    sliceEnd = nil

    fn(...)
    coroutine.yield()
end

-- What the Path tab says while a path through every zone is being worked out, else nil. Second: is it the rest of the path
-- you're on already?
function S.CatchupBusy()
    if job and job.show then return job.text, job.going end
end

-- A spot on a map as a place in the world: its continent and position in yards
local function worldPos(map, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end

    local ok, continent, spot = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))

    if not ok or not continent then return nil end

    return continent, spot and spot.x, spot and spot.y
end

-- A stop's spot with its place in the world in yards, so spots in two zones can be compared
local function placeOf(sp)
    if not (sp and sp.map and sp.x) then return nil end

    local continent, wx, wy = worldPos(sp.map, sp.x, sp.y)

    return { map = sp.map, x = sp.x, y = sp.y, continent = continent, wx = wx, wy = wy }
end

-- Where you are, as placeOf gives it
local function placeNow()
    local map, x, y = S.PlayerPos()

    return map and placeOf({ map = map, x = x, y = y }) or nil
end

-- How far apart two places are: in yards when the game knows both, else dist's rough number
local function apart(a, b)
    if a and b and a.wx and b.wx and a.continent == b.continent then return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end

    return dist(a, b)
end

-- A key for a place, for remembering the trips from there
local function placeKey(place) return place and ("%d:%.0f:%.0f"):format(place.map, place.x, place.y) or nil end

-- Seconds from one place to another: Shortest Path Forever's when it was asked, else a guess (walking, or flying when it's far)
local function tripTime(from, to)
    local known = from and trips[placeKey(from)]

    if known and known[to.map] then return known[to.map] end
    if not from then return 300 end
    if from.wx and to.wx then
        if from.continent ~= to.continent then return 900 end

        local yards = apart(from, to)

        return math.min(yards / 7, 90 + yards / 20)
    end

    return from.map == to.map and 0 or 300
end

-- A quest's level, or 0 when it says nothing about how hard it is. Second: is it only on paper?
local function levelOf(item)
    local level = item.qlevel or 0
    local onPaper = level - (item.level or level) >= ON_PAPER

    return onPaper and 0 or level, onPaper
end

-- The quests the path through every zone leaves out, in groups: they need another quest first, a higher level, or somebody else. One
-- that's in the chain of another quest on the list isn't here: that quest's + shows it.
local function leftOut(all)
    local groups = {}

    for _, key in ipairs({ "locked", "level", "other" }) do
        local group = { key = key, title = GROUP_TITLES[key], items = {} }

        for _, item in ipairs(all.ordered) do if item.state == key and not item.under and not all.byQ[item.qid] then group.items[#group.items + 1] = item end end

        -- the ones you can do soonest first
        if key == "level" then table.sort(group.items, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.qid < b.qid end) end
        if #group.items > 0 then groups[#groups + 1] = group end
    end

    return groups
end

-- Gives a quest's stops their place, and the map they're part of: stop.at, stop.home. home: the map of the quest's zone.
local function locate(q, home)
    -- a stop Questie has no spot for goes with the rest of its quest, else with the quest's zone
    home = (q.pick and q.pick.sp and q.pick.sp.map) or (q.turn.sp and q.turn.sp.map) or home or 0

    for _, stop in ipairs({ q.pick or false, q.doit or false, q.turn }) do
        -- a dungeon is a stop of its own, not part of the zone its entrance is in
        if stop then stop.at = placeOf(stop.sp); stop.home = stop.sp and stop.sp.dungeon and -stop.sp.dungeon or stop.at and stop.at.map or home end
    end
end

-- Everything there is to do in every zone, kept until your quests or your partner's change. From a job only.
-- nil when they changed meanwhile, false when there's nothing to read.
local function gatherAll(partner)
    local zones = S.CatchupZones(partner)
    local c = cache[partner]

    if not (zones and c) then return false end
    if c.all then return c.all end

    local all = { ordered = {}, maps = {}, homes = {}, zones = #zones }

    for i, zone in ipairs(zones) do
        if job then job.text = ("Working out the path: zone %d of %d"):format(i, #zones) end

        local plan = S.CatchupPlan(partner, zone.key)

        if cache[partner] ~= c then return nil end

        -- a zone without a map (a dungeon) goes by its area id, below zero
        for _, item in ipairs(plan and plan.ordered or {}) do
            all.ordered[#all.ordered + 1] = item
            all.maps[item.qid], all.homes[item.qid] = zone.map, zone.map or -zone.key
            item.zone = zone.name
        end
    end

    all.stops, all.byQ, all.left = buildStops(all)

    for _, q in ipairs(all.stops) do breathe(); locate(q, all.homes[q.it.qid]) end

    -- looks at your quests and theirs again: did anything change since the start?
    S.CatchupZones(partner)

    if cache[partner] ~= c then return nil end

    all.groups = leftOut(all)
    c.all = all

    return all
end

-- What you checked off or jumped over by hand on the path so far: those stops, and the quests that can't open without them
local function skipped(all, going)
    local stops, closed = {}, {}
    local any = false

    for i, step in ipairs(going and S.steps or {}) do
        local q = step.qid and QuestiesBestiesDB.manual[i] and all.byQ[step.qid]

        if q and not S.StepSatisfied(step) then
            if step.kind == "pickup" and q.pick then stops[q.pick] = true
            elseif step.kind == "do" and q.doit then stops[q.doit] = true
            else closed[q] = true; any = true end
        end
    end

    while any do
        any = false

        for _, q in ipairs(all.stops) do
            if not closed[q] then for _, preQid in ipairs(q.needs) do if closed[all.byQ[preQid]] then closed[q] = true; any = true end end end
        end
    end

    return stops, closed
end

-- How many quests your log can hold
local function logSize()
    local ok, size = pcall(function() return C_QuestLog.GetMaxNumQuestsCanAccept() end)

    if ok and type(size) == "number" and size > 0 then return size end

    return type(MAX_QUESTLOG_QUESTS) == "number" and MAX_QUESTLOG_QUESTS or 20
end

-- Every stop in the order to do them, as visits to a map: { { map =, stops = { ... }, from = place, choice = { { map =, to = } } } }.
-- here = where you start, first = the map to begin on when there's something to do, going = are you on this path already?
local function walkAll(all, here, first, going)
    local done, closed = skipped(all, going)
    local lists, maps, visits = {}, {}, {}
    local myLevel, room, held = UnitLevel("player") or 0, logSize(), 0
    local order = { pickup = 1, ["do"] = 2, turnin = 3 }
    local cur, everything = here, false

    for _ in pairs(S.log) do held = held + 1 end

    for _, q in ipairs(all.stops) do
        for _, stop in ipairs(closed[q] and {} or { q.pick or false, q.doit or false, q.turn }) do
            if stop and not done[stop] then
                if not lists[stop.home] then lists[stop.home] = {}; maps[#maps + 1] = stop.home end

                lists[stop.home][#lists[stop.home] + 1] = stop
            end
        end
    end

    table.sort(maps)

    -- Is this quest too hard for now? Not once all that's left is handing it in
    local function tooHard(q)
        local level = levelOf(q.it)

        return not everything and level >= myLevel + HARD and not (S.log[q.it.qid] and S.log[q.it.qid].complete)
    end

    local open

    -- Is an earlier stop of a quest out of the way, or will it be after the stops on this map?
    local function past(before, on) return not before or done[before] or (on and before.home == on and open(before, on)) end

    -- Can this stop be done now, or (on = a map) once the stops before it on that map are done?
    open = function(stop, on)
        local q = stop.q

        if stop.kind == "pickup" then
            if held >= room then return false end

            for _, preQid in ipairs(q.needs) do if not done[all.byQ[preQid].turn] then return false end end

            return true
        end

        if stop.kind == "do" then return past(q.pick, on) end

        return past(q.pick, on) and past(q.doit, on)
    end

    -- Can this quest be picked up and got ready without going into that dungeon first?
    local function outside(q, dungeon, depth)
        for _, preQid in ipairs(q.needs) do
            local pre = all.byQ[preQid]

            if not done[pre.turn] then
                if depth > 20 or closed[pre] or tooHard(pre) or pre.turn.home == dungeon or (pre.doit and not done[pre.doit] and pre.doit.home == dungeon) then return false end
                if not outside(pre, dungeon, depth + 1) then return false end
            end
        end

        return true
    end

    -- Is there still a quest for this dungeon to pick up elsewhere? Better to go in once, with all of them
    local function waits(dungeon)
        for _, stop in ipairs(lists[dungeon]) do
            breathe()

            local q = stop.q

            if stop.kind == "do" and q.pick and not done[q.pick] and q.pick.home ~= dungeon and not tooHard(q) and outside(q, dungeon, 0) then return true end
        end

        return false
    end

    -- The maps with something to do, best first: the shortest trip, with a small bonus for more steps there (tried on every
    -- Alliance quest: the least travel in all). A map with only easy quests left, or crafting writs, counts for a tenth.
    local function choices()
        local out, later = {}, {}

        for _, map in ipairs(maps) do
            breathe()

            local count, easy, to, toDist = 0, 0, nil, nil

            for _, stop in ipairs(lists[map]) do
                if not tooHard(stop.q) and open(stop, map) then
                    local level, onPaper = levelOf(stop.q.it)

                    if (onPaper or (level > 0 and level <= myLevel - EASY)) and not S.log[stop.q.it.qid] then easy = easy + 1 else count = count + 1 end
                    if open(stop) then
                        local away = apart(cur, stop.at)

                        if not to or away < toDist then to, toDist = stop, away end
                    end
                end
            end

            if to then
                local at = to.at or { map = map }
                local steps = count > 0 and count or easy
                local rate = steps ^ .25 / (tripTime(cur, at) + 1) * (count > 0 and 1 or .1)

                local list = map < 0 and map ~= first and waits(map) and later or out

                list[#list + 1] = { map = map, to = at, rate = map == first and math.huge or rate }
            end
        end

        if #out == 0 then out = later end

        table.sort(out, function(a, b)
            if a.rate ~= b.rate then return a.rate > b.rate end

            return a.map < b.map
        end)

        first = nil

        return out
    end

    -- Does everything that can be done on a map, the nearest stop first
    local function visit(map, stops)
        while true do
            breathe()

            local best, bestDist

            for _, stop in ipairs(lists[map]) do
                if not done[stop] and not tooHard(stop.q) and open(stop) then
                    local away = apart(cur, stop.at)

                    if not best or away < bestDist - .01 or (math.abs(away - bestDist) <= .01 and order[stop.kind] < order[best.kind]) then best, bestDist = stop, away end
                end
            end

            if not best then break end

            done[best] = true; stops[#stops + 1] = best

            if best.kind == "pickup" then held = held + 1 elseif best.kind == "turnin" then held = held - 1 end
            if best.at then cur = best.at end
        end

        local rest = {}

        for _, stop in ipairs(lists[map]) do if not done[stop] then rest[#rest + 1] = stop end end

        lists[map] = rest
    end

    while true do
        local found = choices()

        if found[1] then
            local last = visits[#visits]

            if not last or last.map ~= found[1].map then last = { map = found[1].map, stops = {}, from = cur, choice = found }; visits[#visits + 1] = last end

            visit(last.map, last.stops)
        elseif not everything then everything = true
        elseif held >= room then room = math.huge
        else break end
    end

    return visits
end

-- The same visits, in the order your partner finished the quests
local function followAll(all, rank, going)
    local done, closed = skipped(all, going)
    local stops, visits = {}, {}

    for _, q in ipairs(all.stops) do if not closed[q] then stops[#stops + 1] = q end end

    for _, stop in ipairs(theirOrder(stops, all.byQ, rank)) do
        if not done[stop] then
            local last = visits[#visits]

            if not last or last.map ~= stop.home then last = { map = stop.home, stops = {} }; visits[#visits + 1] = last end

            last.stops[#last.stops + 1] = stop
        end
    end

    return visits
end

-- Asks Shortest Path Forever how long the trips to a visit's best choices take, one a frame. True when it learned something.
local function measure(visit)
    local api, key = travel(), placeKey(visit and visit.from)
    local learned = false

    -- nothing to choose: one zone left, or it starts where you are
    if not (api and key and visit.choice and #visit.choice > 1) or visit.map == visit.from.map then return false end

    trips[key] = trips[key] or {}

    for i = 1, math.min(MEASURED, #visit.choice) do
        local to = visit.choice[i].to

        if to.x and to.map ~= visit.from.map and trips[key][to.map] == nil then
            coroutine.yield()

            local ok, seconds, why = pcall(api.Estimate, visit.from.map, visit.from.x / 100, visit.from.y / 100, to.map, to.x / 100, to.y / 100)

            -- busy, or you're in a fight: leave it at the guess
            if not ok or (not seconds and why ~= "unreachable") then return learned end

            trips[key][to.map] = seconds or false; learned = true
        end
    end

    return learned
end

-- Path legs from visits, starting at the given one. leg.quests = the quests at that stop
local function legsFrom(visits, from)
    local legs = {}

    for i = from, #visits do
        local visit = visits[i]
        local leg = { n = i, title = visit.map > 0 and S.MapName(visit.map) or visit.map < 0 and S.CatchupZoneName(-visit.map) or "Elsewhere", sub = "", time = "", steps = {}, map = visit.map }

        local seen = {}

        emitAll(leg, visit.stops)

        leg.quests = {}

        for _, stop in ipairs(visit.stops) do
            if not seen[stop.it.qid] then seen[stop.it.qid] = true; leg.quests[#leg.quests + 1] = stop.it end
        end

        leg.levels = levelSpan(leg.quests, levelOf, UnitLevel("player") or 0)

        legs[#legs + 1] = leg
    end

    return legs
end

-- Works out the path over every zone in a job. use(all, legs) gets it; swap(n, legs) gets the legs from the nth one on when a
-- travel time made another zone the better one to go to after the first. going = are you on this path already?
local function planAll(partner, first, going, show, use, swap)
    runJob(function()
        local all, visits

        for _ = 1, 20 do
            all = gatherAll(partner)

            if all ~= nil then break end

            coroutine.yield()
        end

        if not all then whole(use, nil, {}) return end

        local snap = snapOf(partner)
        local rank = S.CatchupOrder(partner) == "theirs" and snap and snap.ordered and snap.rank

        -- Works the order out, with what's known about the trips by now
        local function walk() visits = rank and followAll(all, rank, going) or walkAll(all, placeNow(), first, going) end

        -- Asks for the trips to the nth visit until the best one is a measured one
        local function settle(n)
            local before = visits[n] and visits[n].map

            for _ = 1, 4 do
                if not measure(visits[n]) then break end

                walk()
            end

            return visits[n] and visits[n].map ~= before
        end

        walk()

        if not first then settle(1) end

        local legs = legsFrom(visits, 1)

        -- from here on there's a path to show; what's left is a look at the trip after it
        if job then job.show = nil end

        whole(use, all, legs)

        if swap and settle(2) then whole(swap, 2, legsFrom(visits, 2)) end
    end, show, going)
end

-- What the Catch-up tab lists: { zone =, legs = the zones in path order, groups = the quests the path leaves out, total = quests in
-- zones = zones }. legs is nil while it's being worked out. While you're on that path it's what's left of it.
function S.CatchupOverview(partner)
    local zones, c = S.CatchupZones(partner), cache[partner]
    local catchup = QuestiesBestiesDB.catchup
    local plan = { zone = { key = S.ALL_ZONES, name = "All zones" }, groups = {}, total = 0, zones = #(zones or {}) }

    for _, zone in ipairs(zones or {}) do plan.total = plan.total + zone.count end

    if S.catchupLabel and catchup and catchup.who == partner and catchup.zone == S.ALL_ZONES and #S.legs > 0 then
        plan.legs = {}

        for i = legNow or 1, #S.legs do plan.legs[#plan.legs + 1] = S.legs[i] end

        -- what the path leaves out isn't known yet after a /reload or a quest handed in
        if c and not c.all and not job and (c.tries or 0) < 5 then
            c.tries = (c.tries or 0) + 1

            runJob(function() gatherAll(partner) end)
        end
    elseif c then
        local key = S.CatchupOrder(partner)

        -- a list still being worked out for someone else isn't needed any more
        if job and job.list and job.list ~= partner then
            local other = cache[job.list]

            if other then other.tries = (other.tries or 1) - 1 end

            job = nil
        end

        if c.legs and c.legsKey == key then plan.legs = c.legs
        elseif not job and (c.tries or 0) < 5 then
            -- one that failed isn't tried forever
            c.tries = (c.tries or 0) + 1

            planAll(partner, nil, false, false, function(_, legs) if cache[partner] then cache[partner].legs, cache[partner].legsKey = legs, key end end)

            job.list = partner
        end
    end

    if plan.legs and c and c.all then plan.groups = c.all.groups end

    return plan
end

-- Starts the path through every zone, or works the rest of it out again with the legs you've done kept (keep = how many)
local function startAll(partner, quiet, keep, first)
    local finished = keep and first == nil

    -- Sets the path, or says there's none
    local function use(all, legs)
        local count = 0

        for _, leg in ipairs(legs) do count = count + #leg.steps end

        if keep then
            if not (S.catchupLabel and legNow == keep + 1) then return end

            -- nothing could be read just now: the path stays as it was
            if not all and not finished then return end
            if count > 0 or not finished then S.SetLegsAfter(keep, legs) end
            if finished and S.Opt("chat", true) then
                local after = S.CatchupNext()

                msg(count > 0 and ("%d more step%s opened up. Next: %s"):format(count, count == 1 and "" or "s", S.StepLabel(S.steps[S.CurrentIndex()]))
                    or "You're caught up. Path complete." .. (after and (" " .. after) or ""))
            end

            return
        end

        if count == 0 then
            local wasOn = QuestiesBestiesDB.catchup and QuestiesBestiesDB.catchup.zone == S.ALL_ZONES
            local needs, where

            if all then needs, where = firstFor(all.left, partner) end
            if not quiet then msg("Nothing you can catch up on right now." .. (needs and (" It needs " .. needs .. " first" .. where .. ".") or "")) end
            if wasOn then S.StopFollowing() end

            return
        end

        QuestiesBestiesDB.catchup = { who = partner, zone = S.ALL_ZONES, name = "all zones" }
        S.catchupLabel = "Catching up to " .. S.CatchupLabel(partner) .. " in all zones"
        legNow = nil

        S.SetLegs(legs)

        if quiet then return end

        local left = #all.left

        msg(("Catch-up path: %d steps, %d stop%s, %s, starting in %s."):format(count, #legs, #legs == 1 and "" or "s", S.CatchupOrder(partner) == "theirs" and "in " .. S.PartnerLabel(partner) .. "'s order" or "shortest route", legs[1].title)
            .. (left == 1 and " 1 quest stays out until you've done the one it needs." or left > 0 and (" %d quests stay out until you've done the ones they need."):format(left) or ""))
    end

    -- A travel time changed where to go after the first zone: swap the rest of the path, unless you've moved on
    local function swap(n, legs) if S.catchupLabel and legNow == (keep or 0) + 1 then S.SetLegsAfter((keep or 0) + n - 1, legs) end end

    planAll(partner, first, keep ~= nil, true, use, swap)
end

-- The path moved to another step (nil = past the last one). On to the next zone of a path through every zone: the rest of it is
-- worked out again from here.
function S.CatchupMoved(step)
    local catchup = QuestiesBestiesDB.catchup

    if not (S.catchupLabel and catchup and catchup.zone == S.ALL_ZONES) then legNow = nil return end

    local n, before = #S.legs + 1, legNow

    if step then for i, leg in ipairs(S.legs) do if leg == step.leg then n = i end end end

    legNow = n

    if before and n > before then startAll(catchup.who, true, n - 1, step and step.leg.map) end
end

---------------------------------------------------------------------------
-- Trips to another zone on a catch-up path. With Shortest Path Forever it leads the way there (flights, boats, roads) and
-- Our own arrow takes over again when you arrive. It's only asked for a route when the next step is on another map: its
-- walking routes can take a while, so our own arrow stays until the route is ready.
---------------------------------------------------------------------------
local OWNER = "QuestiesBesties"

-- The trip: { key =, map =, x =, y =, label =, leading = is Shortest Path Forever on it?, waiting = for the end of a fight }
local trip
local listening

-- Are you on this map, or on a smaller one inside it (a cave, a building)?
local function onMap(map)
    local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")

    for _ = 1, 6 do
        if not m or m == 0 then return false end
        if m == map then return true end

        local ok, info = pcall(C_Map.GetMapInfo, m)

        if not (ok and info) or (info.mapType and info.mapType <= 2) then return false end

        m = info.parentMapID
    end

    return false
end

-- Where a step sends you now: a pick-up-and-turn-in goes to the second NPC once you have the quest
local function stepSpot(step)
    if step.kind == "deliver" and step.tmap and S.log[step.qid] then return step.tmap, step.tx, step.ty end

    return step.map, step.x, step.y
end

-- Is Shortest Path Forever leading you for us?
local function leading(api)
    local ok, stop = pcall(api.CurrentStop, OWNER)

    return ok and stop ~= nil
end

-- Its route is ready: our arrow makes room for it. Its route ended (you arrived, or you cleared it): our arrow is back.
local function tripChanged(changes)
    local api = travel()

    if not (api and trip and trip.leading) then return end
    if leading(api) then
        if type(changes) == "table" and changes.replan then S.ClearWaypoint() end
    else
        trip.leading = false

        if QuestiesBestiesDB.path then S.SetWaypoint(S.steps[S.CurrentIndex()]) end
    end
end

-- Asks for the route. Not while it's already leading you somewhere else; after the fight, or outside again, when you're in a
-- fight or a dungeon.
local function askRoute()
    local api = travel()

    trip.waiting = nil

    if not api then return end

    local ok, busy = pcall(api.Active)

    if ok and busy and not leading(api) then return end
    if S.InCombat() or (IsInInstance and IsInInstance() == true) then trip.waiting = true return end

    if not listening and api.Subscribe then listening = pcall(api.Subscribe, function(changes) S.Safe("the trip to the next zone", tripChanged, changes) end) end

    local started, yes = pcall(api.Navigate, OWNER, trip.map, trip.x / 100, trip.y / 100, trip.label)

    trip.leading = started and yes == true
end

local fight = CreateFrame("Frame")

-- Asks for the route that had to wait
local function askNow() if trip and trip.waiting and not onMap(trip.map) then S.Safe("the trip to the next zone", askRoute) end end

fight:RegisterEvent("PLAYER_REGEN_ENABLED")
fight:RegisterEvent("PLAYER_ENTERING_WORLD")
fight:SetScript("OnEvent", function(_, event) if event == "PLAYER_REGEN_ENABLED" then askNow() else C_Timer.After(3, askNow) end end)

-- The path is at this step (nil = no path): starts the trip there when it's on another map, and ends one that's over
function S.TripTo(step)
    if S.testMode then return end

    local map, x, y

    if step and S.catchupLabel and QuestiesBestiesDB.path and S.Opt("catchupTrips", true) then map, x, y = stepSpot(step) end

    local key = map and x and ("%d:%.1f:%.1f"):format(map, x, y) or nil

    if key == (trip and trip.key) then return end

    local was = trip

    trip = key and { key = key, map = map, x = x, y = y, label = S.StepLabel(step) } or nil

    if was and was.leading then
        local api = travel()

        if api then pcall(api.Cancel, OWNER) end
    end

    if trip and not onMap(map) then askRoute() end
end

-- For the chat line of a step on another map: ", in Duskwood, about 4 min away" (the time only with Shortest Path Forever)
function S.TripText(step)
    if not S.catchupLabel then return "" end

    local map, x, y = stepSpot(step)

    if not (map and x) or onMap(map) then return "" end

    local api, here = travel(), placeNow()
    local ok, seconds

    if api and here then ok, seconds = pcall(api.Estimate, here.map, here.x / 100, here.y / 100, map, x / 100, y / 100) end

    return (step.place and ", at " .. step.place or "") .. ", in " .. S.MapName(map) .. ((ok and type(seconds) == "number") and (", about %d min away"):format(math.max(1, math.floor(seconds / 60 + .5))) or "")
end

---------------------------------------------------------------------------
-- A path for one line of the Catch-up list: one quest with what you need before it, or what's listed at one stop, there only.
-- What it's for is kept as pick = { quests = { qid, ... }, map = the stop's map (below zero for a dungeon, nil for one quest), name = }.
---------------------------------------------------------------------------
S.PICKED = "picked"

-- What has to be handed in before you can take a quest: none for one you have or can take now. nil when you can't get there: a
-- level too low, another class, or an earlier quest with that. memo: answers so far.
local function needsFirst(qid, theirs, memo, depth)
    if memo[qid] ~= nil then return memo[qid] or nil end

    memo[qid] = false     -- so a chain that goes round in a circle ends

    local first = {}
    local held = S.log[qid] ~= nil

    if not held and (Q(qid, "requiredLevel") or 0) > (UnitLevel("player") or 0) then return nil end
    if not held and doable(qid) ~= true then
        local any, all = waitsFor(qid)

        if depth > 40 or not (any or all) or outOfReach(qid, 0, {}) then return nil end

        -- one of these will do: one your partner did before one they skipped
        for _, wanted in ipairs({ true, false }) do
            for _, preQid in ipairs(any or {}) do
                if #first == 0 and (theirs[preQid] ~= nil) == wanted and needsFirst(preQid, theirs, memo, depth + 1) then first[1] = preQid end
            end
        end

        if any and #first == 0 then return nil end

        for _, preQid in ipairs(all or {}) do
            if not needsFirst(preQid, theirs, memo, depth + 1) then return nil end

            first[#first + 1] = preQid
        end
    end

    memo[qid] = first

    return first
end

-- The same for one quest on the Catch-up list, kept until your quests or your partner's change
function S.CatchupFirst(partner, qid)
    local c = S.CatchupZones(partner) and cache[partner]
    local snap = snapOf(partner)

    if not (c and snap) or S.IsFlaggedDone(qid) then return nil end

    c.first = c.first or {}

    return needsFirst(qid, snap.completed or {}, c.first, 0)
end

-- Is there something you can do now at this stop of the list, without doing another one first?
function S.CatchupCanBegin(leg)
    local myLevel = UnitLevel("player") or 0

    for _, step in ipairs(leg.steps) do
        local held = S.log[step.qid]

        if step.kind == "do" then if held then return true end
        elseif step.kind == "turnin" then if held and (held.complete or not hasObjectives(step.qid)) then return true end
        elseif openNow(step.qid, myLevel) then return true end
    end

    return false
end

-- What the path you're on is for, while there's something left of it: S.ALL_ZONES, or a stop's map and its quests (nil for a zone's
-- path from the game's map), or nil and one quest. Nothing without a path.
function S.CatchupOn()
    local catchup = QuestiesBestiesDB.catchup

    if not (S.catchupLabel and catchup) or not (S.steps[S.CurrentIndex()] or S.CatchupBusy()) then return nil end
    if catchup.pick then return catchup.pick.map, catchup.pick.quests end
    if catchup.zone == S.ALL_ZONES then return S.ALL_ZONES end

    return uiMapFor(catchup.zone) or -catchup.zone
end

-- Starts such a path
local function startPicked(partner, pick, quiet)
    if job and job.show then job = nil end
    if not pick or not S.CatchupZones(partner) then return false end

    local plan, homes, seen = { ordered = {}, maps = {} }, {}, {}
    local myLevel = UnitLevel("player") or 0

    -- Adds a quest, after the ones it needs when the path is for one quest
    local function add(qid)
        if seen[qid] or S.IsFlaggedDone(qid) then return end

        seen[qid] = true

        for _, preQid in ipairs(not pick.map and S.CatchupFirst(partner, qid) or {}) do add(preQid) end

        local zone = zoneOf(qid)
        local item = { qid = qid, name = name(qid), level = Q(qid, "requiredLevel") or 0, qlevel = Q(qid, "questLevel") or 0, giver = spot(Q(qid, "startedBy")), turnin = spot(Q(qid, "finishedBy")) }

        item.state = S.log[qid] and "inlog" or item.level > myLevel and "level" or doable(qid) and "ready" or "locked"

        plan.ordered[#plan.ordered + 1] = item
        plan.maps[qid] = zone and uiMapFor(zone); homes[qid] = plan.maps[qid] or zone and -zone
    end

    for _, qid in ipairs(pick.quests) do if not S.QuestHidden(qid) then add(qid) end end

    local stops, byQ = buildStops(plan)
    local leg = { n = 1, title = pick.name, sub = "Catching up to " .. S.CatchupLabel(partner), time = "", steps = {} }

    for _, q in ipairs(stops) do locate(q, homes[q.it.qid]) end

    local order

    if pick.map or byQ[pick.quests[1]] then order = orderSteps(leg, stops, byQ, partner, quiet, pick.map and function(stop) return stop.home == pick.map end or nil) end

    if #leg.steps == 0 then
        if not quiet then msg(pick.map and "Nothing you can do in " .. pick.name .. " yet: other stops come first." or "You can't do " .. pick.name .. " yet.") end

        return false
    end

    if cache[partner] then cache[partner].after = nil end

    QuestiesBestiesDB.catchup = { who = partner, zone = S.PICKED, name = pick.name, pick = pick }
    S.catchupLabel = "Catching up to " .. S.CatchupLabel(partner) .. (pick.map and " in " or ": ") .. pick.name

    S.SetLegs({ leg })

    if quiet then return true end

    local count, before = #leg.steps, #plan.ordered - 1
    local steps = ("Catch-up path: %d step%s"):format(count, count == 1 and "" or "s")

    if pick.map then msg(steps .. (" in %s, %s."):format(pick.name, order))
    else msg(steps .. (" for %s%s."):format(pick.name, before > 0 and (", with %d quest%s you need first"):format(before, before == 1 and "" or "s") or "")) end

    return true
end

-- Starts the path for a line of the Catch-up list. pick: see above.
function S.CatchupGo(partner, pick) return startPicked(partner, pick) end

-- Build a Path from the plan, in the chosen order.
function S.CatchupStart(partner, zoneKey, quiet)
    if zoneKey == S.PICKED then return startPicked(partner, QuestiesBestiesDB.catchup and QuestiesBestiesDB.catchup.pick, quiet) end
    if zoneKey == S.ALL_ZONES then
        local zones = S.CatchupZones(partner)

        if not zones or #zones == 0 then return false end

        local snap = snapOf(partner)

        if not quiet and S.CatchupOrder(partner) == "theirs" and not (snap and snap.ordered and snap.rank) then
            msg(S.PartnerLabel(partner) .. "'s version doesn't send the order they did quests in. Using the shortest route instead.")
        end

        trips = {}

        startAll(partner, quiet)

        return true
    end

    if job and job.show then job = nil end

    local plan = S.CatchupPlan(partner, zoneKey)

    if not plan then return false end

    local leg = { n = 1, title = plan.zone.name, sub = "Catching up to " .. S.CatchupLabel(partner), time = "", steps = {} }
    local stops, byQ, left = buildStops(plan, plan.zone.map)
    local order = orderSteps(leg, stops, byQ, partner, quiet)

    if #leg.steps == 0 then
        if quiet then return false end

        local first, where = firstFor(left, partner, plan.zone.name)

        if #left == 0 then msg("Nothing to catch up on in " .. plan.zone.name .. ".")
        else msg("Nothing you can do in " .. plan.zone.name .. " yet." .. (first and (" It needs " .. first .. " first" .. where .. ".") or "")) end

        return false
    end

    if cache[partner] then cache[partner].after = nil end

    QuestiesBestiesDB.catchup = { who = partner, zone = zoneKey, name = plan.zone.name }
    S.catchupLabel = "Catching up to " .. S.CatchupLabel(partner) .. " in " .. plan.zone.name

    S.SetLegs({ leg })

    if not quiet then
        local later = #left == 1 and " 1 quest stays out until you've done the one it needs." or (" %d quests stay out until you've done the ones they need."):format(#left)

        msg(("Catch-up path: %d steps in %s, %s."):format(#leg.steps, plan.zone.name, order) .. (#left > 0 and later or ""))
    end

    return true
end

-- After a /reload, rebuild the catch-up path once Questie is ready. A loading screen (a boat, a portal, a dungeon) comes
-- here too: the path you're on stays, with its check-offs.
function S.CatchupRestore()
    local catchup = QuestiesBestiesDB.catchup

    if not catchup or S.catchupLabel then return end
    if not S.HasQuestie() then return end
    if not S.CatchupStart(catchup.who, catchup.zone, true) then QuestiesBestiesDB.catchup = nil; S.catchupLabel = nil end
end

-- Forgets the catch-up that's being followed
function S.CatchupClear()
    if job and job.show then job = nil end

    QuestiesBestiesDB.catchup = nil; S.catchupLabel = nil
end

-- Opens the world map on a zone, by way of the game itself where it can: an add-on that turns the map can get its later moves blocked in a fight
function S.ShowZoneOnMap(uiMap)
    if not uiMap then return end
    if C_Map.OpenWorldMap then pcall(C_Map.OpenWorldMap, uiMap)
    elseif OpenWorldMap then pcall(OpenWorldMap, uiMap)
    elseif WorldMapFrame then pcall(function() if not WorldMapFrame:IsShown() then ToggleWorldMap() end; WorldMapFrame:SetMapID(uiMap) end) end
end

---------------------------------------------------------------------------
-- Group hints: what a grouped partner could share with you, and you with them
---------------------------------------------------------------------------
-- Questie's race bits by the game's race token. Skyborne have one for each of their two orders.
local RACE_FLAGS = { Human = { 1 }, Orc = { 2 }, Dwarf = { 4 }, NightElf = { 8 }, Scourge = { 16 }, Tauren = { 32 }, Gnome = { 64 }, Troll = { 128 },
    SkyborneElf = { 4294967296, 8589934592 } }

-- Can a character of this race take the quest? Yes when the quest has no race limit or the race is unknown. Partners send their
-- race by its name, "Night Elf", not by the token.
local function theirRaceOK(qid, race)
    local flags, token = Q(qid, "requiredRaces"), S.NormRace(race)

    for one, raceName in pairs(S.RACE_NAME) do if raceName == race then token = one end end

    local bits = token and RACE_FLAGS[token]

    if type(flags) ~= "number" or flags <= 0 or not bits then return true end

    for _, bit in ipairs(bits) do if math.floor(flags / bit) % 2 == 1 then return true end end

    return false
end

-- Why a quest is over for a partner who never did it: they have or did one that comes after it, or one that replaces it. nil when it isn't.
local function overFor(qid, snap)
    for _, field in ipairs({ "nextQuestInChain", "breadcrumbForQuestId" }) do
        local later = Q(qid, field)

        if later and later ~= 0 and snap.completed[later] then return "they already did " .. name(later) end
        if later and later ~= 0 and snap.log[later] then return "they already have " .. name(later) end
    end

    local others = Q(qid, "exclusiveTo")

    if type(others) == "table" then for _, other in ipairs(others) do if snap.completed[other] or snap.log[other] then return "they did " .. name(other) .. " instead" end end end
end

-- Does a quest's requirements look met for a partner, going by their snapshot, class and race?
local function theirDoable(qid, snap, classToken, raceToken)
    if not classOK(qid, classToken) then return false, classText(qid) or "wrong class" end
    if not theirRaceOK(qid, raceToken) then return false, raceText(qid) or "wrong race" end

    -- their professions aren't synced, so it says what the quest takes instead of guessing that they have it
    if type(Q(qid, "requiredSkill")) == "table" then return false, "Requires: " .. (professionText(qid, true) or "needs a profession"):gsub("^needs ", "") end

    local over = overFor(qid, snap)

    if over then return false, over end

    -- some are only there while another quest is in the log
    local parent = Q(qid, "parentQuest")

    if parent and parent ~= 0 and not snap.log[parent] then return false, "only during " .. name(parent) end

    local lvl = Q(qid, "requiredLevel")

    if lvl and snap.level and snap.level > 0 and snap.level < lvl then return false, "Requires: level " .. lvl end

    local pre = Q(qid, "preQuestSingle")

    if type(pre) == "table" and #pre > 0 then
        local any = false

        for _, preQid in ipairs(pre) do if snap.completed[preQid] then any = true end end

        if not any then return false, "Requires: " .. name(pre[1]), pre[1] end
    end

    -- counts only when there's no list of "one of these"; a negative number: that very quest, not one that replaced it
    local grp = not pre and Q(qid, "preQuestGroup")

    if type(grp) == "table" then
        for _, entry in ipairs(grp) do
            local preQid = math.abs(entry)

            if not snap.completed[preQid] and not (entry > 0 and replacedByDone(preQid, snap.completed)) then return false, "Requires: " .. name(preQid), preQid end
        end
    end

    local crumb = breadcrumbIn(qid, snap.log)

    if crumb then return false, "Requires: " .. name(crumb), crumb end

    return true
end

-- What S.CatchupCan found out: { [name] = { stamp =, [qid] = { ok, why, the quest it waits for } } }
local canTake = {}

-- Could this partner pick a quest up now, as far as we know? Second: why not, and the quest it waits for if it's that. By their level, class, race and finished quests,
-- and whether the quest is there for anybody (a holiday). Their professions and reputation aren't synced: one that takes a profession counts as no.
function S.CatchupCan(who, qid)
    local snap, partner = S.snaps[who], S.FindPartner(who)

    if not (snap and S.HasQuestie()) then return true end

    local class, race = partner and partner.class, S.PartnerLooks(partner) or partner and partner.race
    local stamp = table.concat({ tostring(snap), snap.seq or 0, snap.level or 0, class or "", race or "" }, ":")
    local known = canTake[who]

    if not known or known.stamp ~= stamp then known = { stamp = stamp }; canTake[who] = known end

    if not known[qid] then
        local ok, why, needs = theirDoable(qid, { level = snap.level, completed = snap.completed or {}, log = snap.log or {} }, class, race)

        if ok and doable(qid) == false and briefReason((whyNot(qid))) == "event inactive" then ok, why = false, PLAIN["event inactive"] end

        known[qid] = { ok, why, needs }
    end

    return unpack(known[qid], 1, 3)
end

---------------------------------------------------------------------------
-- What your partners still need: the quests you did and they didn't
---------------------------------------------------------------------------
-- Is a quest out of reach for a partner whatever they do first, as far as we know? Another class or race, a profession (theirs aren't
-- synced), over for them, a holiday that isn't on, or behind a quest like that. memo keeps the answers for one partner.
local function neverFor(qid, snap, class, race, memo, depth)
    if snap.completed[qid] or snap.log[qid] or depth > 30 then return false end
    if memo[qid] ~= nil then return memo[qid] end

    memo[qid] = false     -- for a circle in the data

    local never = not classOK(qid, class) or not theirRaceOK(qid, race) or type(Q(qid, "requiredSkill")) == "table" or overFor(qid, snap) ~= nil
        or doable(qid) == false and briefReason((whyNot(qid))) == "event inactive"

    local pre, grp = Q(qid, "preQuestSingle"), Q(qid, "preQuestGroup")

    if not never and type(pre) == "table" and #pre > 0 then
        never = true

        for _, preQid in ipairs(pre) do never = never and neverFor(preQid, snap, class, race, memo, depth + 1) end
    elseif not never and type(grp) == "table" then
        for _, entry in ipairs(grp) do
            local preQid = math.abs(entry)

            never = never or neverFor(preQid, snap, class, race, memo, depth + 1) and not (entry > 0 and replacedByDone(preQid, snap.completed))
        end
    end

    memo[qid] = never

    return never
end

-- Puts quests in order: the lowest level first, and what follows on a quest right after it. root = the quest one follows on, all the way back
local function inChains(items)
    local byId, after, first, out, seen = {}, {}, {}, {}, {}

    table.sort(items, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        if a.qlevel ~= b.qlevel then return a.qlevel < b.qlevel end
        if a.name ~= b.name then return a.name < b.name end

        return a.qid < b.qid
    end)

    for _, item in ipairs(items) do byId[item.qid] = item end

    for _, item in ipairs(items) do
        local before

        eachEarlier(item.qid, EARLIER, function(preQid) before = before or byId[preQid] and preQid end)

        local list = first

        if before then after[before] = after[before] or {}; list = after[before] end

        list[#list + 1] = item
    end

    -- Adds a quest and what follows on it
    local function add(item, root)
        if seen[item.qid] then return end

        seen[item.qid] = true; out[#out + 1] = item; item.root = root

        for _, following in ipairs(after[item.qid] or {}) do add(following, root) end
    end

    for _, item in ipairs(first) do add(item, item.qid) end
    for _, item in ipairs(items) do add(item, item.qid) end     -- quests that need each other

    return out
end

-- What S.CatchupTheirs found out last: { stamp =, zones = }
local theirs = {}

-- The quests you did that at least one of these partners still needs, zone by zone: { { key =, map =, name =, levels =, quests = { items like
-- the ones in a plan, with the state "done" }, need = { [partner] = how many of them } }, ... } by name. For each partner without what's
-- out of reach for them and what's grey for them, unless something that isn't grey needs it first.
function S.CatchupTheirs(who)
    if not S.HasQuestie() then return {} end

    S.Refresh()

    local people, stamp = {}, { who or "", myStamp() }

    for i, one in ipairs(S.CatchupMembers(who)) do
        local snap, partner = S.snaps[one], S.FindPartner(one)

        people[i] = { name = one, snap = { completed = snap.completed or {}, log = snap.log or {} }, level = snap.level or 0, class = partner and partner.class,
            race = S.PartnerLooks(partner) or partner and partner.race }

        stamp[#stamp + 1] = table.concat({ tostring(snap), snap.seq or 0, people[i].level, people[i].class or "", people[i].race or "" }, ":")
    end

    stamp = table.concat(stamp, "|")

    if theirs.stamp == stamp then return theirs.zones end

    local byPlace, zones = {}, {}

    for _, one in ipairs(people) do
        local range = one.level > 0 and (askRange(UnitQuestTrivialLevelRange, one.name) or greyRange())
        local listed, grey, needed, memo = {}, {}, {}, {}

        for qid in pairs(S.completed) do
            if not one.snap.completed[qid] and Q(qid, "name") and not neverFor(qid, one.snap, one.class, one.race, memo, 0) then
                listed[qid] = true

                if range and not one.snap.log[qid] and isGrey(qid, one.level, range) then grey[qid] = true end
            end
        end

        if next(grey) then for qid in pairs(listed) do if not grey[qid] then markNeeded(qid, listed, needed, 0, one.snap.completed) end end end

        for qid in pairs(listed) do
            local area = (needed[qid] or not grey[qid]) and zoneOf(qid)

            if area then
                local map = uiMapFor(area)
                local place = map or -area
                local zone = byPlace[place]

                if not zone then
                    zone = { key = area, map = map, name = S.CatchupZoneName(area), quests = {}, need = {}, has = {} }
                    byPlace[place] = zone; zones[#zones + 1] = zone
                end

                zone.need[one.name] = (zone.need[one.name] or 0) + 1

                if not zone.has[qid] then
                    zone.has[qid] = true
                    zone.quests[#zone.quests + 1] = { qid = qid, name = name(qid), level = Q(qid, "requiredLevel") or 0, qlevel = Q(qid, "questLevel") or 0, zone = zone.name, state = "done" }
                end
            end
        end
    end

    for _, zone in ipairs(zones) do
        zone.quests = inChains(zone.quests)
        zone.levels = levelSpan(zone.quests, function(item) return item.qlevel end, UnitLevel("player") or 0)
    end

    table.sort(zones, function(a, b) return a.name < b.name end)

    theirs = { stamp = stamp, zones = zones }

    return zones
end

-- Quests either of you could share with the other while grouped. Your two hide options for Catch-up count here too:
-- unavailable is anything that can't be taken now, low-level goes by the level of the one who'd take it.
-- out.hidden: how many quests each list lost to them.
function S.ShareCandidates(partner)
    local snap = S.snaps[partner]
    local out = { theirs = {}, mine = {}, hidden = { theirs = 0, mine = 0 } }

    if not snap then return out end

    local hideGrey, hideUnavailable = hideOptions()
    local myLevel, theirLevel = UnitLevel("player") or 0, snap.level or 0
    local myRange = hideGrey and greyRange()
    local theirRange = hideGrey and (askRange(UnitQuestTrivialLevelRange, partner) or myRange)   -- the ranges differ little by level

    -- Adds a quest to a list, unless the options leave it out
    local function add(list, item, level, range)
        if (hideUnavailable and not item.ok) or (range and level > 0 and isGrey(item.qid, level, range)) then out.hidden[list] = out.hidden[list] + 1
        else out[list][#out[list] + 1] = item end
    end

    S.Refresh()

    local questie = S.HasQuestie()
    local entry = S.FindPartner(partner)
    local partnerClass = entry and entry.class
    local reach = {}

    for qid, quest in pairs(snap.log or {}) do
        if not S.log[qid] and not S.IsFlaggedDone(qid) and not S.QuestHidden(qid) then
            local ok, why = true, nil

            if questie then
                local d = doable(qid)

                if d == false then
                    local text, st = whyNot(qid)

                    ok = false; why = outOfReach(qid, 0, reach) or S.PlainReason(text)

                    local lvl = Q(qid, "requiredLevel"); if lvl and (UnitLevel("player") or 0) < lvl then why = "Requires: level " .. lvl end
                end
            end

            add("theirs", { qid = qid, name = (quest.title and quest.title ~= "" and quest.title) or name(qid), ok = ok, why = why }, myLevel, myRange)
        end
    end

    for qid, quest in pairs(S.log or {}) do
        if not snap.log[qid] and not (snap.completed and snap.completed[qid]) then
            local can = S.CanShare(qid)

            if can ~= false then
                local ok, why = true, nil

                if questie then ok, why = theirDoable(qid, snap, partnerClass, S.PartnerLooks(entry) or entry and entry.race) end

                add("mine", { qid = qid, name = quest.title or name(qid), ok = ok, why = why }, theirLevel, theirRange)
            end
        end
    end

    local function srt(a, b) if a.ok ~= b.ok then return a.ok end return a.name < b.name end

    table.sort(out.theirs, srt); table.sort(out.mine, srt)

    return out
end

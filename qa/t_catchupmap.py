# The Catch-up list and your path as numbered pins on the game's map, with the numbers their rows have, and every button that opens it.
# Pick-up spots, hand-in spots, shared pins, what's faded, and the list beside it.
import sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t))
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
P = sim.Player("Kaelith Emberfall", [(305, "In My Log")], [6], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('QuestiesBestiesDB.opts = QuestiesBestiesDB.opts or {}; QuestiesBestiesDB.opts.catchupHideGrey, QuestiesBestiesDB.opts.catchupHideUnavailable = false, false')     # both on by default
do('''
local Q, N = QUESTIE_Q, QUESTIE_N
for id in pairs(Q) do Q[id] = nil end
N[20] = { name = "Near Tal", spawns = { [500] = { { 10, 10 } } } }
N[21] = { name = "Next to Tal", spawns = { [500] = { { 10.5, 10.5 } } } }
N[22] = { name = "Across the Map", spawns = { [500] = { { 80, 70 } } } }
local function quest(id, name, giver, ender, level, extra) Q[id] = { name = name, zoneOrSort = 500, requiredLevel = level, questLevel = level, startedBy = giver, finishedBy = { { ender } } }; for k, v in pairs(extra or {}) do Q[id][k] = v end end
quest(301, "Ready One", { { 20 } }, 22, 30)
quest(302, "Ready Two", { { 21 } }, 22, 31)
quest(303, "Ready Elsewhere", { { 12 } }, 22, 32)
quest(304, "From an Item", { nil, nil, { 5001 } }, 22, 33)
quest(305, "In My Log", { { 20 } }, 22, 34)
quest(306, "Too High", { { 22 } }, 20, 55)
Q[310] = { name = "Other Zone", zoneOrSort = 600, requiredLevel = 30, questLevel = 34, startedBy = { { 12 } }, finishedBy = { { 12 } } }
quest(307, "Wizards Only", { { 20 } }, 22, 30, { requiredClasses = 128 })
C_Map.GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end
C_Map.GetMapArtLayerTextures = function() local t = {}; for i = 1, 12 do t[i] = 1000 + i end return t end
WP = nil
TomTom.AddWaypoint = function(self, map, x, y, opts) WP = { map = map, x = x, y = y, title = opts and opts.title }; return {} end
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb", class = "HUNTER" } }
S.snaps["Brannoc Ashvale"] = { log = {}, completed = { [301] = true, [302] = true, [303] = true, [304] = true, [305] = true, [306] = true, [307] = true, [310] = true }, rank = {}, seq = 3, at = time() - 100, level = 60, source = "live", name = "Brannoc Ashvale" }
''')
do('S.UI_Toggle(true); S.UI_Tab("catchup"); S.UI_Update()')

# The quests of a zone's list, with their place in it
def rows(): return {int(k): int(v) for k, v in do('local out, n = {}, 0; for _, group in ipairs(S.CatchupPlan(S.CatchupWho(), 500).groups) do for _, it in ipairs(group.items) do n = n + 1; out[it.qid] = n end end return out').items()}

# The shown pins: text, faded, lit, and the quests on them
def pins():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "list") and rawget(c, "num") then
    local q = {}; for _, mark in ipairs(c.list) do q[#q + 1] = mark.place.qid end
    out[#out + 1] = { text = c.num:GetText(), alpha = c:GetAlpha(), lit = c.glow:IsShown(), quests = q, pin = c } end; walk(c) end end end
if WorldMapFrame:IsVisible() then walk(WorldMapFrame:GetCanvas()) end
return out''')
    return [{"text": str(p["text"]), "faded": float(p["alpha"]) < .9, "lit": bool(p["lit"]), "quests": sorted(int(q) for q in p["quests"].values()), "pin": p["pin"]} for p in r.values()]
def pin(qid): return next((p for p in pins() if qid in p["quests"]), None)
def showing(): return do('return S.GameMapOpen() and QuestiesBestiesMapPanel:IsVisible()')
def click_map(): do('S.UI_ShowMap(1500)'); sim.pump(1)
def side():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") then out[#out + 1] = { n = c.badge:GetText(), kind = c.mark:GetText(), label = c.label:GetText(), sub = c.sub:GetText() } end; walk(c) end end end
walk(QuestiesBestiesMapPanel); return out''')
    return [{k: clean(v) for k, v in x.items()} for x in r.values()]

n = rows()
check("setup: the list has all seven quests", sorted(n) == [301, 302, 303, 304, 305, 306, 307], n)
click_map()
check("it opens our tab on the game's map", showing())
title = lambda: clean(do('return QuestiesBestiesMapPanel.title:GetText()'))
check("titled with the zone", "Riverglades" in title(), title())
p = pin(301)
check("quests given next to each other share a pin, with both numbers", p and p["text"] == "%d,%d" % (n[301], n[302]) and p["quests"] == [301, 302], pins())
check("ready quests aren't faded", p and not p["faded"], p)
p = pin(306)
check("a quest above your level is faded", p and p["faded"], p)
p = pin(305)
check("a quest in your log is pinned where you hand it in", p and p["quests"] == [305, 306], pins())
check("a quest you can't take has no pin", pin(307) is None)
s = side()
check("the list beside it lists the rest with their numbers", sorted(int(x["n"]) for x in s) == sorted(v for k, v in n.items() if k != 307), s)
def hover(name):
    do('''GameTooltip._lines = {}; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") and c.label:GetText() == "%s" then c._scripts.OnEnter(c); c._scripts.OnLeave(c) end; walk(c) end end end walk(QuestiesBestiesMapPanel)''' % name)
    return [clean(x) for x in do('return GameTooltip._lines').values()]
check("hovering one: a quest an item starts says so", any("item" in x for x in hover("From an Item")), hover("From an Item"))
check("hovering one: why it's faded", any("needs 55" in x for x in hover("Too High")), hover("Too High"))
check("a quest given in another zone isn't on this map, but in the list beside it", pin(303) is None and any(x["label"] == "Ready Elsewhere" for x in s), s)

check("the list beside it: hand in for a quest in your log", any(x["label"] == "In My Log" and x["kind"] == "?" for x in s), s)

# hover a quest in the list beside it: its pin lights up
do('''local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") and c.label:GetText() == "Ready One" then ROW = c end; walk(c) end end end walk(QuestiesBestiesMapPanel); ROW._scripts.OnEnter(ROW)''')
check("hovering a quest lights up its pin only", [q["quests"] for q in pins() if q["lit"]] == [[301, 302]], pins())
do('ROW._scripts.OnLeave(ROW)')
check("and it goes out again", not any(q["lit"] for q in pins()))

# a heading per zone: a click turns the map there
HEADS = '''HEADS = {}; local out = {}; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "chev") then out[#out + 1] = c.chev:GetText() .. c.name:GetText(); HEADS[c.name:GetText()] = c end; walk(c) end end end walk(QuestiesBestiesMapPanel); return table.concat(out, " ")'''
heads = lambda: str(do(HEADS))
check("a short list: every zone unfolded", "-Riverglades" in heads() and "+" not in heads(), heads())
do('''local places = {}; for i = 1, 80 do places[i] = { kind = "pickup", qid = i, quest = "Quest " .. i, npc = "Somebody", n = i, map = i <= 40 and 1500 or 1600, spawns = { { x = i, y = i } } } end
S.GameMapShow(1500, { title = "Many", places = places })'''); sim.pump(1)
check("a long one: only the zone on the map", heads() == "-Riverglades +Riverpaw Hollow" and len(side()) == 40, heads())
do('local h = HEADS["Riverpaw Hollow"]; h:GetScript("OnClick")(h, "LeftButton")'); sim.pump(1); check("a click on the other: the map goes there, and that one is open", heads() == "+Riverglades -Riverpaw Hollow" and do('return WorldMapFrame:GetMapID()') == 1600, heads())
do('local h = HEADS["Riverglades"]; h:GetScript("OnClick")(h, "RightButton")'); sim.pump(1); check("a right-click unfolds one yourself", heads() == "-Riverglades -Riverpaw Hollow", heads())

# keeps up with the list
click_map()
do('S.ReadCompleted = function() return { [6] = true, [301] = true } end; S.completed = { [6] = true, [301] = true }; if S.Refresh then S.Refresh() end; S.UI_Update()'); sim.pump(2)
n2 = rows()
check("a quest you finish leaves the map and the numbers follow the list", 301 not in n2 and pin(301) is None and pin(302) and pin(302)["text"] == str(n2[302]), (n2, pins()))

# the minimap button's right-click, /qb map and the key binding
do('S.UI_PathMap()'); check("a right-click on the minimap button: the quest log again", not showing() and do('return WorldMapFrame:IsShown()'))
do('WorldMapFrame._shown = false; S.UI_PathMap()'); sim.pump(1); check("and with the map closed: it opens on our tab, where you are", showing() and do('return WorldMapFrame:GetMapID() == C_Map.GetBestMapForUnit("player")'), title())
do('WorldMapFrame._shown = false; QuestiesBesties_Bind("map")'); check("the key binding as well", showing())

# another add-on that opens its own tab with the map: ours, since you asked for it
do('''THEIRS = CreateFrame("Button", nil, QuestMapFrame, "LargeSideTabButtonTemplate"); THEIRS.SelectedTexture:Show(); WorldMapFrame._shown = false; S.UI_ShowMap(1500); THEIRS.SelectedTexture:Show()'''); sim.pump(1)
check("another add-on's tab opens with the map: ours comes first", showing() and not do('return THEIRS.SelectedTexture:IsShown()'))
do('THEIRS.SelectedTexture:Show()'); sim.pump(1); check("a click on theirs after that: theirs", not showing()); do('THEIRS:Hide()')

# the game opens it by itself when it can: what an add-on opens can be blocked later on
do('OLD = OpenWorldMap; BY = {}; OpenWorldMap = function() BY[#BY + 1] = "us" end; C_Map.OpenWorldMap = function(id) BY[#BY + 1] = "game"; OLD(id) end; S.UI_ShowMap(1500)'); sim.pump(1)
check("by way of the game itself where it can", list(do('return BY').values()) == ["game"] and showing(), list(do('return BY').values())); do('OpenWorldMap = OLD; C_Map.OpenWorldMap = nil')

# in a fight the game doesn't let an add-on open its map
do('INCOMBAT = true; WorldMapFrame._shown = false; S.UI_ShowMap(1500)'); sim.pump(1)
check("in a fight: we say so", not do('return WorldMapFrame:IsShown()') and any("in a fight" in str(c) for c in P.chat()), P.chat()); do('INCOMBAT = false')

# the Path tab's Map button
do('S.CatchupStart("Brannoc Ashvale", 500, true); S.UI_Tab("path"); S.UI_Update(); local b = S.UI_Page("path").b3; b._scripts.OnClick(b, "LeftButton")'); sim.pump(1)
check("Path: Map shows your path, where the next step is", showing() and title().startswith("Catching up to") and do('return WorldMapFrame:GetMapID()') == 1500, title())
steps = [str(x) for x in do('local out = {}; for i, s in ipairs(S.steps) do out[i] = s.kind .. ":" .. (s.qid or 0) end return out').values()]
nums = sorted({int(x["n"]) for x in side()})
check("numbered like the steps", nums == list(range(1, len(steps) + 1)), (nums, steps))
check("a line from step to step", do('local n = 0; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if c._kind == "Line" then n = n + 1 end; walk(c) end end end walk(WorldMapFrame:GetCanvas()); return n') > 0)

# Catch-up's Show on map
do('S.UI_Tab("catchup"); S.UI_Update()'); sim.pump(3); do('S.UI_Update(); local b = S.UI_Page("catchup").map; b._scripts.OnClick(b, "LeftButton")'); sim.pump(1)
check("Show on map, also with a path on: that zone's quests", showing() and "Riverglades" in title() and not title().startswith("Catching") and len(pins()) > 0, title())
do('S.StopFollowing(); S.UI_Update()'); sim.pump(1)
do('ME = C_Map.GetBestMapForUnit; C_Map.GetBestMapForUnit = function() return 1600 end; S.UI_ZoneChanged(); S.UI_Update()'); sim.pump(2); do('local b = S.UI_Page("catchup").map; b._scripts.OnClick(b, "LeftButton")'); sim.pump(1)
check("you're in another zone that has something: that one", do('return WorldMapFrame:GetMapID()') == 1600 and "Riverpaw" in title(), title()); do('C_Map.GetBestMapForUnit = ME')

# the small maps in the details: the areas you've explored are drawn over the plain zone, also one you find while the add-on runs
do('''EXPLORED = { { textureWidth = 300, textureHeight = 200, offsetX = 100, offsetY = 50, fileDataIDs = { 9001, 9002 } } }
C_MapExplorationInfo = { GetExploredMapTextures = function(map) return map == 1500 and EXPLORED or nil end }''')
def patches():
    do('if QuestiesBestiesDetails then QuestiesBestiesDetails:Hide() end; S.UI_QuestDetails(302)'); sim.pump(1)
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if c._kind == "Texture" and type(c._tex) == "number" and c._tex > 9000 then out[c._tex] = true end; walk(c) end end end
walk(QuestiesBestiesDetails); local list = {}; for id in pairs(out) do list[#list + 1] = id end return list''')
    return sorted(int(x) for x in r.values())
check("explored areas are drawn", patches() == [9001, 9002], patches())
do('EXPLORED[2] = { textureWidth = 128, textureHeight = 128, offsetX = 500, offsetY = 300, fileDataIDs = { 9003 } }')
check("a newly explored area too, without a /reload", patches() == [9001, 9002, 9003], patches())
do('EXPLORED = nil'); check("nothing explored: the plain zone", patches() == [], patches())
check("no errors", P.errors() == 0 and not any("snag" in str(c) for c in P.chat()), P.chat())
print("ALL OK" if ok else "SOME FAILED")

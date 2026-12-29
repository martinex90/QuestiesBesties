# The Map tab: the Catch-up list as numbered pins, with the numbers its rows have. Pick-up spots,
# hand-in spots for quests in your log, faded when it can't be done yet. It follows the list, a hovered quest lights up its pin,
# and the Path tab's Map button does the same for the catch-up path you're on, with a line from step to step.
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
do('S.UI_Toggle(true); S.UI_Tab("catchup"); local p = S.UI_Page("catchup"); p.zone = 500; S.UI_Update()')

# The Catch-up rows by quest: number and group colour text
def rows():
    r = do('''local out = {}; for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.it and not r.chainRow then out[r.it.qid] = r.text:GetText() end end return out''')
    return {int(k): int(re.search(r"(\d+)\.", clean(v)).group(1)) for k, v in r.items()}

# The shown pins: text, faded, lit, and the quests on them
def pins():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "list") and rawget(c, "num") then
    local q = {}; for _, mark in ipairs(c.list) do q[#q + 1] = mark.place.qid end
    out[#out + 1] = { text = c.num:GetText(), alpha = c:GetAlpha(), lit = c.glow:IsShown(), quests = q, pin = c } end; walk(c) end end end
if S.UI_Page("map"):IsVisible() then walk(S.UI_Page("map")) end
return out''')
    return [{"text": str(p["text"]), "faded": float(p["alpha"]) < .9, "lit": bool(p["lit"]), "quests": sorted(int(q) for q in p["quests"].values()), "pin": p["pin"]} for p in r.values()]
def pin(qid): return next((p for p in pins() if qid in p["quests"]), None)
def showing(): return do('return S.UI_CurrentTab() == "map" and S.UI_Page("map"):IsVisible()')
def click_map(): do('local b = S.UI_Page("catchup").map; b._scripts.OnClick(b, "LeftButton")'); sim.pump(1)
def side():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") then out[#out + 1] = { n = c.badge:GetText(), kind = c.mark:GetText(), label = c.label:GetText(), sub = c.sub:GetText() } end; walk(c) end end end
walk(S.UI_Page("map")); return out''')
    return [{k: clean(v) for k, v in x.items()} for x in r.values()]

n = rows()
check("setup: the list has all seven quests", sorted(n) == [301, 302, 303, 304, 305, 306, 307], n)
click_map()
check("Show on map opens the Map tab", showing())
check("titled with the partner and zone", "Riverglades" in str(do('return S.UI_Page("map").title:GetText()')), do('return S.UI_Page("map").title:GetText()'))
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
check("the list beside it: a quest an item starts says so", any(x["label"] == "From an Item" and x["sub"].startswith("starts from an item") for x in s), s)
check("the list beside it: why a quest is faded", any(x["label"] == "Too High" and "Requires: level 55" in x["sub"] for x in s), s)
check("a quest given in another zone isn't on this map, but in the list beside it", pin(303) is None and any(x["label"] == "Ready Elsewhere" for x in s), s)

check("the list beside it: hand in for a quest in your log", any(x["label"] == "In My Log" and x["kind"] == "?" for x in s), s)

# a click in the list beside it goes to that quest's zone
def side_click(name): do('''local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") and c.label:GetText() == "%s" then c._scripts.OnClick(c, "LeftButton"); return true end; if walk(c) then return true end end end end walk(S.UI_Page("map"))''' % name); sim.pump(1)
side_click("Ready Elsewhere")
check("a click in the list beside it goes to its zone", pin(303) is not None and pin(301) is None, pins())
side_click("Ready One")
check("and back", pin(301) is not None, pins())

# the areas you've explored are drawn over the plain zone, and one you find while the add-on runs comes along
do('''EXPLORED = { { textureWidth = 300, textureHeight = 200, offsetX = 100, offsetY = 50, fileDataIDs = { 9001, 9002 } } }
C_MapExplorationInfo = { GetExploredMapTextures = function(map) return map == 1500 and EXPLORED or nil end }''')
def patches():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if c._kind == "Texture" and type(c._tex) == "number" and c._tex > 9000 then out[#out + 1] = c._tex end; walk(c) end end end
walk(S.UI_Page("map")); return out''')
    return sorted(int(x) for x in r.values())
do('S.ViewerRedraw()'); sim.pump(1)
check("explored areas are drawn", patches() == [9001, 9002], patches())
do('EXPLORED[2] = { textureWidth = 128, textureHeight = 128, offsetX = 500, offsetY = 300, fileDataIDs = { 9003 } }; S.ViewerRedraw()'); sim.pump(1)
check("a newly explored area too, without a /reload", patches() == [9001, 9002, 9003], patches())
do('EXPLORED = nil; S.ViewerRedraw()'); sim.pump(1)
check("nothing explored: the plain zone, no errors", patches() == [] and P.errors() == 0, (patches(), P.errors()))

# hover a quest in the list beside it: its pin lights up
do('''local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") and c.label:GetText() == "Ready One" then ROW = c end; walk(c) end end end walk(S.UI_Page("map")); ROW._scripts.OnEnter(ROW)''')
check("hovering a quest lights up its pin only", [q["quests"] for q in pins() if q["lit"]] == [[301, 302]], pins())
do('ROW._scripts.OnLeave(ROW)')
check("and it goes out again", not any(q["lit"] for q in pins()))

# zooming in splits shared pins
do('local v; for _, c in ipairs(S.UI_Page("map")._children) do if c._scripts and c._scripts.OnMouseWheel and c._scripts.OnMouseDown then v = c end end; VIEW = v; for i = 1, 9 do v._scripts.OnMouseWheel(v, 1) end')
sim.pump(1)
check("zooming in splits a shared pin", len(pin(301)["quests"]) == 1 and len(pin(302)["quests"]) == 1, pins())

# keeps up with the list, zoom and all
z = do('return S.UI_Page("map").sub:GetText()')
do('S.ReadCompleted = function() return { [6] = true, [301] = true } end; S.completed = { [6] = true, [301] = true }; if S.Refresh then S.Refresh() end; S.UI_Update()'); sim.pump(1)
do('S.UI_Tab("catchup")'); n2 = rows(); do('S.UI_Tab("map")'); sim.pump(1)
check("a quest you finish leaves the map and the numbers follow the list", 301 not in n2 and pin(301) is None and pin(302) and pin(302)["text"] == str(n2[302]), (n2, pins()))
rows = do("""local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then
    if rawget(c, "row") and rawget(c, "badge") then local top = function(o) return GEOM.rect(o)[4] end; out[#out + 1] = { top(c) - top(c.badge), top(c) - top(c.mark), top(c) - top(c.label), c:GetHeight(), c.sub:GetText() ~= "" and 1 or 0 } end
    walk(c) end end end
walk(S.UI_Page("map")); return out""")
rows = [tuple(r.values()) for r in rows.values()]
check("the list: number, what to do and quest on one line", rows and all(abs(r[0] - r[1]) < .1 and abs(r[1] - r[2]) < .1 for r in rows), rows[:4])
check("...and a row without a second line is lower", {r[4]: r[3] for r in rows} and all((r[3] < 25) == (r[4] == 0) for r in rows), rows[:4])
check("the zoom stays", "zoom" in str(do('return S.UI_Page("map").sub:GetText()')), do('return S.UI_Page("map").sub:GetText()'))
tab = lambda key: (do('for _, b in ipairs(QuestiesBestiesFrame.Tabs) do if b:GetText() == "%s" then b._scripts.OnClick(b, "LeftButton") end end' % key), sim.pump(1))
title = lambda: str(do('return S.UI_Page("map").title:GetText()'))
tab("Catch-up"); tab("Map")
check("away and back by the tabs: still zoomed in", showing() and "zoom" in str(do('return S.UI_Page("map").sub:GetText()')))
tab("Catch-up"); do('local p = S.UI_Page("catchup"); p.zone = 600; p.manual = true; S.UI_Update()'); tab("Map")
check("another zone in the Catch-up list: the tab shows that one, not zoomed in", pin(310) is not None and "Riverpaw" in title() and "zoom" not in str(do('return S.UI_Page("map").sub:GetText()')), (pins(), title()))
do('OLDBEST = C_Map.GetBestMapForUnit; S.UI_Page("catchup").manual = nil; C_Map.GetBestMapForUnit = function() return 1500 end; S.UI_ZoneChanged()'); sim.pump(1)
check("you walk into another zone: the map follows", "Riverglades" in title() and pin(302) is not None, (title(), pins()))
do('C_Map.GetBestMapForUnit = OLDBEST; S.UI_PathMap()'); check("a right-click on the minimap button closes it", not do('return QuestiesBestiesFrame:IsShown()'))
do('S.UI_PathMap()'); sim.pump(1); check("and opens it", showing() and "Riverglades" in title(), title())
tab("Catch-up"); do('local p = S.UI_Page("catchup"); p.zone = 500; p.manual = true; S.UI_Update()')

# in a fight: it still opens with its pins
do('OLD_COMBAT = S.InCombat; S.InCombat = function() return true end'); click_map()
check("opens with its pins in a fight too", showing() and len(pins()) > 0, pins())
do('S.InCombat = OLD_COMBAT')

# the Path tab's Map button, on a catch-up path
do('S.CatchupStart("Brannoc Ashvale", 500, true); S.UI_Tab("path"); S.UI_Update(); local b = S.UI_Page("path").b3; b._scripts.OnClick(b, "LeftButton")'); sim.pump(1)
check("Path: Map shows the catch-up path", showing() and title().startswith("Catching up to"), title())
steps = do('local out = {}; for i, s in ipairs(S.steps) do out[i] = s.kind .. ":" .. (s.qid or 0) end return out')
steps = [str(x) for x in steps.values()]
nums = sorted({int(x["n"]) for x in side()})
check("Path: numbered like the steps", nums == list(range(1, len(steps) + 1)), (nums, steps))
check("Path: a line from step to step", do('local n = 0; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if c._kind == "Line" then n = n + 1 end; walk(c) end end end walk(S.UI_Page("map")); return n') > 0)
tab("Catch-up"); tab("Map"); check("from Catch-up the tab shows the list", title().startswith("Catch up to"), title())
tab("Path"); tab("Map"); check("from Path the path", title().startswith("Catching up to"), title())
tab("Sync"); tab("Map"); check("from Sync what it had", title().startswith("Catching up to"), title())
do('S.StopFollowing(); S.UI_Update()'); sim.pump(1)
check("you stop the path: the Catch-up list instead", title().startswith("Catch up to") and len(pins()) > 0, title())

# All zones: the steps the path would take, numbered like the stops in the list
do('S.UI_Tab("catchup"); local p = S.UI_Page("catchup"); p.zone = S.ALL_ZONES; p.manual = true; S.UI_Update()'); sim.pump(3); tab("Map")
legs = do('local out = {}; for i, l in ipairs(S.CatchupPlan(S.catchupWho, S.ALL_ZONES).legs or {}) do for _, s in ipairs(l.steps) do out[#out + 1] = i end end return out')
check("All zones: its stops are on the map", "All zones" in title() and len(pins()) > 0 and sorted({int(x["n"]) for x in side()}) == sorted({int(n) for n in legs.values()}), (title(), side()))
do('HEADS = {}')
heads = lambda: do('''local out = {}; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "chev") then out[#out + 1] = c.chev:GetText() .. c.name:GetText(); HEADS[c.name:GetText()] = c end; walk(c) end end end walk(S.UI_Page("map")); return table.concat(out, " ")''')
check("a short list: every zone unfolded", "-Riverglades" in str(heads()) and "-Riverpaw Hollow" in str(heads()) and "+" not in str(heads()), heads())
do('''local places = {}; for i = 1, 80 do places[i] = { kind = "pickup", qid = i, quest = "Quest " .. i, npc = "Somebody", n = i, map = i <= 40 and 1500 or 1600, spawns = { { x = i, y = i } } } end
S.ViewerShowPlaces("Many", places, 1500, { what = "quest" })'''); sim.pump(1)
check("a long one: only the zone on the map", str(heads()) == "-Riverglades +Riverpaw Hollow" and len(side()) == 40, heads())
do('local h = HEADS["Riverpaw Hollow"]; h:GetScript("OnClick")(h, "LeftButton")'); sim.pump(1); check("a click on the other: that one", str(heads()) == "+Riverglades -Riverpaw Hollow", heads())
do('local h = HEADS["Riverglades"]; h:GetScript("OnClick")(h, "RightButton")'); sim.pump(1); check("a right-click unfolds one yourself", str(heads()) == "-Riverglades -Riverpaw Hollow", heads())

# wide: the list beside the map; narrow: under it. The map keeps its shape and stays on the page
def boxes(w, h):
    do('QuestiesBestiesDB.opts.size = { %d, %d }; S.UI_Update()' % (w, h)); sim.pump(1)
    r = do('''local page, view, list = S.UI_Page("map"), nil, nil
for _, c in ipairs(page._children) do if c._scripts and c._scripts.OnMouseWheel then view = c elseif c == QuestiesBestiesViewerScroll._parent then list = c end end
local out = {}; for i, o in ipairs({ page, view, list }) do local r = GEOM.rect(o); out[i] = { r[1], r[2], r[3], r[4] } end return out''')
    return [tuple(x.values()) for x in r.values()]
for w, h in ((920, 560), (380, 560), (620, 760), (1200, 760)):
    page, view, listed = boxes(w, h)
    lo, hi = (min(view[0], view[2]), min(view[1], view[3])), (max(view[0], view[2]), max(view[1], view[3]))
    pl, ph = (min(page[0], page[2]), min(page[1], page[3])), (max(page[0], page[2]), max(page[1], page[3]))
    ll, lh = (min(listed[0], listed[2]), min(listed[1], listed[3])), (max(listed[0], listed[2]), max(listed[1], listed[3]))
    inside = lambda a, b: a[0] >= pl[0] - 1 and a[1] >= pl[1] - 1 and b[0] <= ph[0] + 1 and b[1] <= ph[1] + 1
    apart = ll[0] >= hi[0] or lh[1] <= lo[1]
    check("%d x %d: map and list on the page, next to each other or under, in the map's shape" % (w, h), inside(lo, hi) and inside(ll, lh) and apart and abs((hi[1] - lo[1]) / (hi[0] - lo[0]) - 668 / 1002) < .01 and (ll[0] >= hi[0]) == (w >= 700), (page, view, listed))
do('QuestiesBestiesDB.opts.size = nil; S.UI_Update()'); sim.pump(1)
check("no errors", P.errors() == 0, P.errors())
print("ALL OK" if ok else "SOME FAILED")

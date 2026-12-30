# Our tab on the game's own map: its list over the quest log and its pins over the map, next to the tabs of other add-ons. It follows the zone
# the map shows, takes nothing of the game's away, and nothing of it runs when the game opens or closes its map.
import catchlist, os, sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t))
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
BRAN, YSO = "Brannoc Ashvale", "Ysolde Fen"
P = sim.Player("Kaelith Emberfall", [(305, "In My Log")], [6], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('''
local Q, N = QUESTIE_Q, QUESTIE_N
for id in pairs(Q) do Q[id] = nil end
N[20] = { name = "Near Tal", spawns = { [500] = { { 10, 10 } } } }
N[21] = { name = "Next to Tal", spawns = { [500] = { { 11.5, 11 } } } }
N[22] = { name = "Across the Map", spawns = { [500] = { { 80, 70 } } } }
local function quest(id, name, giver, ender, level, zone) Q[id] = { name = name, zoneOrSort = zone or 500, requiredLevel = level, questLevel = level, startedBy = giver, finishedBy = { { ender } } } end
quest(301, "Ready One", { { 20 } }, 22, 30)
quest(302, "Ready Two", { { 21 } }, 22, 31)
quest(303, "Ready Elsewhere", { { 12 } }, 22, 32)
quest(305, "In My Log", { { 20 } }, 22, 34)
quest(306, "Too High", { { 22 } }, 20, 55)
quest(310, "Other Zone", { { 12 } }, 12, 30, 600)
WP = nil
TomTom.AddWaypoint = function(self, map, x, y, opts) WP = { map = map, x = x, y = y, title = opts and opts.title }; return {} end
QuestiesBestiesDB.partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb", class = "HUNTER" }, { name = "%s", on = true, k1 = "cc", k2 = "dd", class = "MAGE" } }
local all = {}; for id in pairs(Q) do all[id] = true end
S.snaps["%s"] = { log = {}, completed = all, rank = {}, seq = 3, at = time(), level = 40, source = "live", name = "%s" }
S.snaps["%s"] = { log = {}, completed = { [301] = true }, rank = {}, seq = 3, at = time(), level = 40, source = "live", name = "%s" }
TICK(S, S.CatchupJoin({ "%s", "%s" })); QuestiesBestiesFrame:Hide()
TAB, PANEL = QuestiesBestiesMapTab, QuestiesBestiesMapPanel
CALLED = {}
for _, name in ipairs({ "Hide", "Show", "SetPoint", "ClearAllPoints", "SetParent", "SetSize", "SetScale", "SetScript", "HookScript", "SetFrameLevel" }) do
    for _, frame in ipairs({ WorldMapFrame, QuestMapFrame, WorldMapFrame:GetCanvas() }) do
        local real = frame[name]; frame[name] = function(...) CALLED[#CALLED + 1] = name; return real(...) end
    end
end''' % (BRAN, YSO, BRAN, BRAN, YSO, YSO, BRAN, YSO))
L.execute(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "audit.lua"), encoding="utf-8").read())
# The Catch-up tab's stops, and whether they're open
def stops(): return { re.sub(r"^\d+\.\s+", "", clean(r["text"])): r["fold"] == "common-button-list-minus" for r in catchlist.rows(do) if re.match(r"\d", clean(r["text"])) }
def errors(): return P.errors(), [c for c in P.chat() if "snag" in str(c)]
def open_map(zone=1500): do('WorldMapFrame:SetMapID(%d); WorldMapFrame._shown = true' % zone); sim.pump(1)
def press(what): do('local t = %s; t._scripts.OnMouseUp(t, "LeftButton", true)' % what); sim.pump(1)
def pins():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "list") and rawget(c, "num") then
    local q = {}; for _, mark in ipairs(c.list) do q[#q + 1] = mark.place.qid end
    local r = GEOM.rect(c); out[#out + 1] = { text = c.num:GetText(), lit = c.glow:IsShown(), quests = q, x = (r[1] + r[3]) / 2, y = (r[2] + r[4]) / 2, high = r[4] - r[2], pin = c } end; walk(c) end end end
if WorldMapFrame:IsVisible() then walk(WorldMapFrame:GetCanvas()) end
return out''')
    return [dict(text=str(p["text"]), lit=bool(p["lit"]), quests=sorted(int(q) for q in p["quests"].values()), x=p["x"], y=p["y"], high=p["high"], pin=p["pin"]) for p in r.values()]
def pin(qid): return next((p for p in pins() if qid in p["quests"]), None)
def side():
    r = do('''local out = {}
local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") then
    local chips = {}; for _, one in ipairs(rawget(c, "chips") or {}) do if one:IsShown() then chips[#chips + 1] = one.name:GetText() .. ":" .. one.state end end
    out[#out + 1] = { n = c.badge:GetText(), label = c.label:GetText(), sub = c.sub:GetText(), chips = chips } end; walk(c) end end end
if PANEL:IsVisible() then walk(PANEL) end; return out''')
    return [dict(n=x["n"], label=clean(x["label"]), sub=clean(x["sub"]), chips=list(x["chips"].values())) for x in r.values()]
title = lambda: clean(do('return PANEL.title:GetText()'))
row = lambda name, btn="LeftButton": do('local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "row") and rawget(c, "badge") and c.label:GetText():find("%s", 1, true) then c._scripts.OnClick(c, "%s"); return true end; if walk(c) then return true end end end end; return walk(PANEL)' % (name, btn))
up = lambda: (bool(do('return PANEL:IsShown()')), bool(do('return TAB.SelectedTexture:IsShown()')))

# --- the tabs
open_map()
check("closed to begin with: the quest log is as it was, no pins", up() == (False, False) and pins() == [], (up(), pins()))
check("without other tabs there's one for the quest log above ours", do('local r = nil; for _, c in ipairs(QuestMapFrame._children) do if c._template == "LargeSideTabButtonTemplate" and c ~= TAB then QUESTS = c end end return QUESTS:IsShown() and QUESTS.SelectedTexture:IsShown() and QUESTS:GetBottom() > TAB:GetTop()'))
press("TAB")
check("a click opens it", up() == (True, True) and not do('return QUESTS.SelectedTexture:IsShown()'), up())
rect = lambda what: tuple(do('local r = GEOM.rect(%s); return { r[1], r[2], r[3], r[4] }' % what).values())
check("it covers the quest log, all of it, above what's in it and under the window's edge", rect("PANEL") == rect("QuestMapFrame") and 100 < do('return PANEL:GetFrameLevel()') < 500, (rect("PANEL"), do('return PANEL:GetFrameLevel()')))

# --- the list and the pins
s = side()
check("what there is to catch up on in the zone on the map, numbered", sorted(x["label"] for x in s) == ["In My Log", "Ready Elsewhere", "Ready One", "Ready Two", "Too High"] and sorted(int(x["n"]) for x in s) == [1, 2, 3, 4, 5] and "5 to go" in title() and "Riverglades" in title(), (title(), s))
check("a heading for each zone when there are more", do('local n = 0; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "chev") then n = n + 1 end; walk(c) end end end walk(PANEL); return n') == 2)
check("with a chip for you and each partner", next(x for x in s if x["label"] == "Ready One")["chips"] == ["You:can", "Brannoc:done", "Ysolde:done"] and next(x for x in s if x["label"] == "Ready Two")["chips"][2] == "Ysolde:can", s)
canvas = rect("WorldMapFrame:GetCanvas()")
p = pin(306)
where = lambda p: ((p["x"] - canvas[0]) / (canvas[2] - canvas[0]) * 100, (canvas[3] - p["y"]) / (canvas[3] - canvas[1]) * 100)
check("a pin is where the quest is on the game's map", p and all(abs(a - b) < .2 for a, b in zip(where(p), (80, 70))), p and where(p))
check("as big as on our own map, whatever the map's scale", abs(p["high"] - 14) < .1, p)
check("two givers next to each other share one", pin(301)["quests"] == [301, 302, 305] or pin(301)["quests"] == [301, 302], pins())
found = [str(x) for x in do('return (AUDIT(PANEL, "map panel"))').values()]
check("nothing overlaps or sticks out", not found, found)
do('local c = WorldMapFrame:GetCanvas(); c._scale = 2.1'); sim.pump(1); canvas = rect("WorldMapFrame:GetCanvas()")
check("zoomed in: they come apart, stay in place and keep their size", pin(301)["quests"] == [301] and pin(302)["quests"] == [302] and all(abs(a - b) < .2 for a, b in zip(where(pin(306)), (80, 70))) and abs(pin(306)["high"] - 14) < .1, pins())
do('local c = WorldMapFrame:GetCanvas(); c._scale = .697'); sim.pump(1)
do('WP = nil'); row("Ready Two")
check("a click on a quest puts the arrow there", do('return WP and WP.title ~= nil'), do('return WP'))
row("Ready Two", "RightButton"); check("a right-click opens its details, beside the map", do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails:GetLeft() >= WorldMapFrame:GetRight()'), rect("QuestiesBestiesDetails"))
do('QuestiesBestiesDetails:Hide()')

# --- it follows the map, and what happens
open_map(1600); check("another zone on the map: that one", [x["label"] for x in side()] == ["Other Zone"] and "Riverpaw Hollow" in title() and pin(306) is None, (title(), side()))
open_map(947); s = side()
check("a map without any: the zones that have something", [x["label"] for x in s] == ["Riverglades (30-55)  5 to catch up", "Riverpaw Hollow (30)  1 to catch up"] or all("to catch up" in x["label"] for x in s) and len(s) == 2, (title(), s))
heads = lambda: do('local n = 0; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if rawget(c, "chev") then n = n + 1 end; walk(c) end end end walk(PANEL); return n')
check("no heading over a list of one, the title says it", heads() == 0, heads())
row("Riverglades"); sim.pump(1); check("a click on one opens it", do('return WorldMapFrame:GetMapID()') == 1500 and "Riverglades" in title(), title())
do('S.ReadCompleted = function() return { [6] = true, [301] = true } end; S.completed = { [6] = true, [301] = true }; S.Refresh(); S.UI_Update()'); sim.pump(2)
check("a quest you finish leaves it", not any(x["label"] == "Ready One" for x in side()) and pin(301) is None, side())
do('INCOMBAT = true'); open_map(947); row("Riverpaw"); sim.pump(1); check("in a fight the map isn't turned", do('return WorldMapFrame:GetMapID()') == 947 and any("in a fight" in str(c) for c in P.chat())); do('INCOMBAT = false'); open_map(1500)

# --- All zones: back to the list of zones
push = lambda name: (do('PANEL.%s._scripts.OnClick(PANEL.%s)' % (name, name)), sim.pump(1))
shown = lambda name: bool(do('return PANEL.%s:IsShown()' % name))
zones = lambda: title() == "All zones" and len(side()) == 2 and all("to catch up" in x["label"] for x in side()) and not shown("all")
check("a zone has the All zones button", shown("all") and "Riverglades" in title(), title())
push("all"); check("a click: the list of zones, and the map stays", zones() and do('return WorldMapFrame:GetMapID()') == 1500, (title(), side()))
do('S.GameMapStale()'); sim.pump(2); check("it stays when something changes", zones(), title())
found = [str(x) for x in do('return (AUDIT(PANEL, "map panel"))').values()]; check("nothing overlaps", not found, found)
row("Riverglades"); sim.pump(1); check("the zone the map already has: its quests again", "Riverglades" in title() and shown("all"), title())
push("all"); row("Riverpaw"); sim.pump(1); check("another one: the map goes there", do('return WorldMapFrame:GetMapID()') == 1600 and "Riverpaw Hollow" in title(), title())
push("all"); open_map(1500); check("turning the map yourself: the zone on it", "Riverglades" in title(), title())
open_map(947); check("a map without any has no button, it is the list", not shown("all") and title() == "Nothing to catch up on here", title()); open_map(1500)

# --- your path
do('PANEL.go._scripts.OnClick(PANEL.go)'); sim.pump(2)
check("Start path: your path, step by step, with a line", do('return S.catchupLabel ~= nil') and title().startswith("Catching up to") and len(side()) >= 5 and not any(x["chips"] for x in side()) and
      do('local n = 0; local function walk(f) for _, c in ipairs(f._children) do if c._shown then if c._kind == "Line" then n = n + 1 end; walk(c) end end end walk(WorldMapFrame:GetCanvas()); return n') > 0, (title(), side()))
push("all"); check("All zones from your path", zones() and clean(do('return PANEL.switch:GetText()')) == "Your path", title())
push("switch"); check("and back to your path", title().startswith("Catching up to"), title())
push("all"); row("Riverglades"); sim.pump(1); check("a zone from there: that zone, not your path", "Riverglades" in title() and not title().startswith("Catching") and side()[0]["chips"], title())
push("switch"); check("your path is still there", title().startswith("Catching up to"), title())
do('PANEL.switch._scripts.OnClick(PANEL.switch)'); sim.pump(1); check("This zone: the list again", "Riverglades" in title() and clean(do('return PANEL.switch:GetText()')) == "Your path", title())
do('PANEL.switch._scripts.OnClick(PANEL.switch)'); sim.pump(1); do('PANEL.go._scripts.OnClick(PANEL.go)'); sim.pump(1)
check("Stop path: it's stopped, and the list is back", do('return S.catchupLabel == nil') and "Riverglades" in title() and not do('return PANEL.switch:IsShown()'), title())
do('PANEL.open._scripts.OnClick(PANEL.open)'); sim.pump(1); check("Open window: Catch-up on that zone", do('return QuestiesBestiesFrame:IsShown() and S.UI_CurrentTab() == "catchup" and #S.CatchupPlan(S.CatchupWho(), "all").legs > 1') and stops()["Riverglades"] and not stops()["Riverpaw Hollow"], stops())
do('S.UI_Page("catchup").unfolded = {}; S.UI_ShowCatchup(600)'); sim.pump(1); check("...for another zone: that one", stops()["Riverpaw Hollow"], stops()); do('QuestiesBestiesFrame:Hide()')

# --- the quest log comes back
press("QUESTS"); check("the quest log's tab: ours is gone, pins too", up() == (False, False) and pins() == [] and do('return QUESTS.SelectedTexture:IsShown()'), (up(), pins()))
press("TAB"); do('for _, h in ipairs(HOOKS) do if h[1] == "QuestMapFrame_ShowQuestDetails" then h[2]() end end'); check("a quest you click in the tracker too", up() == (False, False), up())

# --- another add-on's tabs, like Shortest Path's
do('''THEIRS = {}
for i = 1, 2 do
    local t = CreateFrame("Button", nil, QuestMapFrame, "LargeSideTabButtonTemplate"); THEIRS[i] = t
    t:ClearAllPoints(); if i == 1 then t:SetPoint("TOPLEFT", QuestMapFrame, "TOPRIGHT", 0, -28) else t:SetPoint("TOP", THEIRS[1], "BOTTOM", 0, -3) end
    t:SetCustomOnMouseUpHandler(function() for k, one in ipairs(THEIRS) do one:SetChecked(k == i) end end); t:SetChecked(i == 2)
end'''); sim.pump(1)
check("ours goes under theirs, and ours for the quest log goes away", do('return TAB:GetTop() < THEIRS[2]:GetBottom() and math.abs(TAB:GetLeft() - THEIRS[2]:GetLeft()) < 1 and not QUESTS:IsShown()'))
press("TAB"); check("only ours looks open", up() == (True, True) and not do('return THEIRS[1].SelectedTexture:IsShown() or THEIRS[2].SelectedTexture:IsShown()'))
press("THEIRS[2]"); check("a click on theirs: ours is gone", up() == (False, False) and do('return THEIRS[2].SelectedTexture:IsShown()'), up())
press("TAB"); do('for _, h in ipairs(HOOKS) do if h[1] == "QuestMapFrame_ShowQuestDetails" then h[2]() end end'); check("closed any other way: the one that was open looks open again", up() == (False, False) and do('return THEIRS[2].SelectedTexture:IsShown() and not THEIRS[1].SelectedTexture:IsShown()'))

# --- nothing the game could trip over
press("TAB")
bad = do('''local out = {}
local function walk(f) if f._scripts and (f._scripts.OnShow or f._scripts.OnHide) then out[#out + 1] = tostring(f._name or f._template or f._kind) end; for _, c in ipairs(f._children) do walk(c) end end
walk(WorldMapFrame); return out''')
check("nothing of ours runs when the map opens or closes", list(bad.values()) == [], list(bad.values()))
check("none of the game's frames is touched", list(do('return CALLED').values()) == [] and not do('return next(WorldMapFrame._scripts) or next(QuestMapFrame._scripts) or next(WorldMapFrame:GetCanvas()._scripts)'), list(do('return CALLED').values()))
check("no errors", errors() == (0, []), errors())

P.L.execute(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "audit.lua"), encoding="utf-8").read())
# --- the whole first name is on every chip, whatever the size of the letters; a long nickname too
def names(where, show):
    bad, seen = [], 0
    for scale in (.86, .93, 1, 1.07, 1.13, 1.25, 1.4):
        P.L.execute("FONT_SCALE = %s" % scale); do(show); sim.pump(2); out, n = do("return CUT_NAMES()"); seen += n; bad += ["%s: %s" % (scale, x) for x in out.values()]
    P.L.execute("FONT_SCALE = 1"); do(show); check("whole names on the chips " + where, seen > 10 and not bad, (seen, bad[:4]))
names("on the map's tab", "S.UI_Update()")

# --- a client without that map
P2 = sim.Player("Ysolde Fen", [], [], level=38, account=ACC, questie=True, tomtom=True, pre='QuestMapFrame = false')
check("a client without the quest log in its map goes without the tab", P2.L.eval('rawget(_G, "QuestiesBestiesMapTab") == nil') and P2.errors() == 0, P2.chat())
print("ALL OK" if ok else "SOME FAILED")

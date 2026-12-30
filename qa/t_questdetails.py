# Catch-up's hover names the zone and town; a click opens the quest details window: info, then the pick-up and hand-in,
# each with a small map (a quarter of the zone around the pin, wheel to zoom, drag to move, click for Sterling's full map).
# The place line sets the arrow. Path steps open it too.
import catchlist, sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r", "", str(t))
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
P = sim.Player("Kaelith Emberfall", [], [6], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('''
local Q, N = QUESTIE_Q, QUESTIE_N
N[10].spawns[500][2] = { 42, 64 }
N[13] = { name = "Wandering Wil", spawns = { [500] = { { 30, 30 } } }, waypoints = { [500] = { { { 30, 30 }, { 35, 32 }, { 40, 30 } } } } }
Q[90] = { name = "Long Road", zoneOrSort = 500, requiredLevel = 30, questLevel = 34, startedBy = { { 10 } }, finishedBy = { { 12 } } }
Q[91] = { name = "Fish Tale", zoneOrSort = 500, requiredLevel = 30, questLevel = 34, startedBy = { { 11 } }, finishedBy = { { 11 } } }
Q[92] = { name = "Torn Note", zoneOrSort = 500, requiredLevel = 30, questLevel = 34, startedBy = { nil, nil, { 5001 } }, finishedBy = { { 13 } } }
local DB = QuestieLoader:ImportModule("QuestieDB")
DB.QueryItemSingle = function(id, k) if id == 5001 and k == "name" then return "Torn Note" end end
C_Map.GetMapInfoAtPosition = function(map, x, y) if map == 1500 and x < .5 then return { mapID = 1501, name = "Westwind Camp" } end return { mapID = map, name = "Zone" } end
C_Map.GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end
C_Map.GetMapArtLayerTextures = function() local t = {}; for i = 1, 12 do t[i] = 1000 + i end return t end
WP = nil
TomTom.AddWaypoint = function(self, map, x, y, opts) WP = { map = map, x = x, y = y, title = opts and opts.title }; return {} end
S.ReadCompleted = function() return { [6] = true } end
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb", class = "HUNTER" } }
S.snaps["Brannoc Ashvale"] = { log = {}, completed = { [90] = true, [91] = true, [92] = true }, rank = {}, seq = 3, at = time() - 100, level = 39, source = "live", name = "Brannoc Ashvale" }
ASKED = {}; C_QuestLog.RequestLoadQuestByID = function(qid) ASKED[#ASKED + 1] = qid end
'''); catchlist.open_all(do, sim.pump)

# Hovers the Catch-up row for a quest; returns the tooltip's lines
def hover(qid):
    return [clean(t) for t in do('''local p = S.UI_Page("catchup")
for _, r in ipairs(p.planRows) do if r:IsShown() and r.it and r.it.qid == %d and not r.chainRow then r._scripts.OnEnter(r); return GameTooltip._lines or {} end end
return {}''' % qid).values()]

# The details window's text: name, info, and each shown block's place line
def shown_details():
    res = do('''local d = QuestiesBestiesDetails
if not (d and d:IsShown()) then return nil end
local out = { name = d.name:GetText(), info = d.info:GetText(), blocks = {} }
for i, b in ipairs(d.blocks) do if b:IsShown() then out.blocks[#out.blocks + 1] = { text = b.text:GetText(), map = b.map:IsShown(), pins = #b.map.st.pinList, paths = #b.map.st.paths } end end
return out''')
    if res is None: return None
    return {"name": str(res["name"]), "info": clean(res["info"]), "blocks": [{"text": clean(b.text), "map": bool(b.map), "pins": int(b.pins), "paths": int(b.paths)} for b in res["blocks"].values()]}

# --- hover
lines = hover(90)
check("hover: starts at the NPC, zone, town and coordinates", any(l.startswith("Starts at  Warden Tal, Riverglades, Westwind Camp (4") for l in lines), lines)
check("hover: ends at, in another zone", any(l == "Ends at  Far Guy, Riverpaw Hollow (10, 10)" for l in lines), lines)
check("hover: no 'click for details' line", not any("details" in l.lower() for l in lines), lines)
lines = hover(92)
check("hover: a quest an item starts says so", any(l == "Starts from an item  Torn Note" for l in lines), lines)

# --- click a row: the details window
do('local p = S.UI_Page("catchup"); for _, r in ipairs(p.planRows) do if r:IsShown() and r.it and r.it.qid == 90 and not r.chainRow then r._scripts.OnClick(r, "LeftButton") return end end')
d = shown_details()
check("click a row: the details window opens", d is not None and d["name"] == "Long Road", d)
check("details: levels in the info", d and "Quest 90" in d["info"] and "level 34" in d["info"] and "needs 30" in d["info"], d and d["info"])
chips = lambda: [(c.name.GetText(c.name), c.state) for c in do('return QuestiesBestiesDetails.chips').values() if c.IsShown(c)]
check("details: a chip for you and your partner, at the top", chips() == [("You", "can"), ("Brannoc", "done")] and do('local d = QuestiesBestiesDetails; return d.chips[1]:GetTop() <= d.name:GetBottom() and d.chips[1]:GetBottom() >= d.info:GetTop()'), chips())
do('local c = QuestiesBestiesDetails.chips[2]; c:GetScript("OnEnter")(c)')
check("details: hovering a partner's chip says it in words", any("has turned in and completed this quest." in clean(l) for l in do('return GameTooltip._lines').values()))
check("details: nothing about a summary or rewards nobody knows", not do('local d = QuestiesBestiesDetails; return d.summary:IsShown() or d.rewards:IsShown() or d.choose:IsShown()'))
check("details: pick up with its place", d and len(d["blocks"]) == 2 and d["blocks"][0]["text"].startswith("Pick up: Warden Tal, Riverglades, Westwind Camp (4"), d)
check("details: hand in in another zone", d and d["blocks"][1]["text"] == "Hand in: Far Guy, Riverpaw Hollow (10, 10)", d)
check("details: a map for each, a pin for every spawn", d and d["blocks"][0]["map"] and d["blocks"][1]["map"] and d["blocks"][0]["pins"] == 2 and d["blocks"][1]["pins"] == 1, d)
check("details: beside the main window, not on it", do('local a, b = QuestiesBestiesDetails, QuestiesBestiesFrame; return a:GetLeft() >= b:GetRight() or a:GetRight() <= b:GetLeft()'))

# the small map: a quarter of the zone around the pin, kept inside the zone
m = do('''local m = QuestiesBestiesDetails.blocks[1].map; local st = m.st
local vw = m.view:GetWidth(); local W = m.canvas:GetWidth()
return { vw = vw, W = W, ox = st.ox, zoom = st.zoom, ok = st.ox <= 0 and st.ox >= vw - W }''')
check("small map: zoomed to a quarter of the zone (twice the view's width)", abs(float(m["W"]) - 2 * float(m["vw"])) < 1.5 and m["zoom"] == 2, dict(m.items()))
check("small map: the zone always covers the view", bool(m["ok"]), dict(m.items()))
do('local m = QuestiesBestiesDetails.blocks[1].map; m.view._scripts.OnMouseWheel(m.view, 1)')
check("small map: the wheel zooms in", do('return QuestiesBestiesDetails.blocks[1].map.st.zoom') > 2)

# drag moves it; a drag is not a click
do('''IsMouseButtonDown = function() return true end
GetCursorPosition = function() return 100, 100 end
local m = QuestiesBestiesDetails.blocks[1].map; OX0 = m.st.ox
m.view._scripts.OnMouseDown(m.view, "LeftButton")
GetCursorPosition = function() return 80, 110 end
m.view._scripts.OnUpdate(m.view, .02)
m.view._scripts.OnMouseUp(m.view, "LeftButton")
IsMouseButtonDown = function() return false end''')
check("small map: dragging moves it", do('return QuestiesBestiesDetails.blocks[1].map.st.ox ~= OX0 and QuestiesBestiesDetails.blocks[1].map.st.dragged'))
check("small map: a drag doesn't open the game's map", not do('return WorldMapFrame:IsShown()'))

# a plain click: the game's map, on our tab with this quest
do('''GetCursorPosition = function() return 100, 100 end
local m = QuestiesBestiesDetails.blocks[1].map
m.view._scripts.OnMouseDown(m.view, "LeftButton"); m.view._scripts.OnMouseUp(m.view, "LeftButton")''')
sim.pump(1)
panel = lambda: clean(do('return QuestiesBestiesMapPanel.title:GetText()'))
check("small map: a click opens the game's map on our tab", do('return S.GameMapOpen() and QuestiesBestiesMapPanel:IsVisible() and WorldMapFrame:GetMapID()') == 1500)
check("titled with the quest", panel() == "Long Road", panel())
m = do('''local out = { pins = {}, tips = {}, texts = {} }
local function walk(f)
    for _, r in ipairs(f._children) do if r._kind == "FontString" and r._shown and r:GetText() then out.texts[#out.texts + 1] = r:GetText() end end
    for _, c in ipairs(f._children) do
        if c:IsShown() then
            if rawget(c, "list") and rawget(c, "num") then
                out.pins[#out.pins + 1] = c.num:GetText(); c._scripts.OnEnter(c)
                for _, l in ipairs(GameTooltip._lines or {}) do out.tips[#out.tips + 1] = l end
                PIN = c
            end
            walk(c)
        end
    end
end
walk(WorldMapFrame:GetCanvas()); walk(QuestiesBestiesMapPanel)
return out''')
pins, tips, texts = [str(x) for x in m["pins"].values()], [clean(x) for x in m["tips"].values()], [clean(x) for x in m["texts"].values()]
check("a ! on each place it starts", pins == ["!", "!"], pins)
check("the pin names the NPC, spot and what to do", any(t.startswith("Warden Tal (4") for t in tips) and any(t.startswith("Long Road") and t.endswith("pick up") for t in tips), tips)
check("the list has both places", "!" in texts and "?" in texts, texts)
do('WP = nil; PIN._scripts.OnMouseUp(PIN, "LeftButton")')
check("a click on a pin sets the arrow", do('return WP ~= nil and WP.map') == 1500)
do('S.StopFollowing()'); sim.pump(1)
check("starting or stopping a path leaves it alone", panel() == "Long Road", panel())
do('WorldMapFrame:SetMapID(1600)'); sim.pump(1); check("its other zone: still this quest", panel() == "Long Road", panel())
do('WorldMapFrame:SetMapID(947)'); sim.pump(1); check("a map where it has nothing: the zones again", panel() != "Long Road", panel())
again = lambda: (do('local m = QuestiesBestiesDetails.blocks[1].map; m.onClick(1500)'), sim.pump(1))
again(); do('local b = QuestiesBestiesMapPanel.switch; b._scripts.OnClick(b)'); sim.pump(1); check("This zone: the zone again", panel() != "Long Road" and do('return WorldMapFrame:GetMapID()') == 1500, panel())
again(); do('WorldMapFrame._shown = false'); sim.pump(3); do('WorldMapFrame._shown = true'); sim.pump(1); check("the next time you open the map it's gone", panel() != "Long Road", panel())
do('INCOMBAT = true; WorldMapFrame._shown = false'); again(); check("in a fight the game doesn't let us open it: we say so", not do('return WorldMapFrame:IsShown()') and any("in a fight" in str(c) for c in P.chat()), P.chat())
do('INCOMBAT = false; S.UI_Tab("catchup")')

# at the standard size and place the details fit beside the main window
do('S.UI_QuestDetails(90)'); do('if not QuestiesBestiesDetails:IsShown() then S.UI_QuestDetails(90) end')
check("the details fit beside the main window, on the screen", do('local a, b = QuestiesBestiesFrame, QuestiesBestiesDetails; return b:GetLeft() >= a:GetRight() and b:GetRight() <= UIParent:GetWidth() and a:GetLeft() >= 0 and a:GetTop() <= UIParent:GetHeight()'), do('local a, b = QuestiesBestiesFrame, QuestiesBestiesDetails; return table.concat({ a:GetLeft(), a:GetRight(), a:GetTop(), b:GetLeft(), b:GetRight() }, " ")'))

# the place line sets the arrow
do('QuestiesBestiesDetails.blocks[1].head._scripts.OnClick(QuestiesBestiesDetails.blocks[1].head)')
wp = do('return WP')
check("place line: sets the TomTom arrow there", wp is not None and wp["map"] == 1500 and abs(float(wp["x"]) - .405) < .001, wp and dict(wp.items()))

# same NPC: one map; started by an item: no map; a wanderer: its path
do('S.UI_QuestDetails(91)')
d = shown_details()
check("same NPC: one block, 'Pick up and hand in'", d and len(d["blocks"]) == 1 and d["blocks"][0]["text"].startswith("Pick up and hand in: Old Marn the Fisher"), d)
do('S.UI_QuestDetails(92)')
d = shown_details()
check("item start: says so, no map", d and d["blocks"][0]["text"] == "Pick up: starts from an item: Torn Note" and not d["blocks"][0]["map"], d)
check("wanderer: its path on the hand-in map", d and d["blocks"][1]["map"] and d["blocks"][1]["paths"] == 1, d)
check("wanderer: the path is drawn", do('local n = 0; for _, l in ipairs(QuestiesBestiesDetails.blocks[2].map.st.lines) do if l:IsShown() then n = n + 1 end end return n') == 2)
do('S.UI_QuestDetails(92)')
check("the same quest again closes it", shown_details() is None)

# --- what the quest asks and gives
do('''local Q = QUESTIE_Q
Q[90].objectivesText = { "Bring 5 Shiny Scales to Far Guy.", "", "Good luck, <name>." }
QuestieLoader:ImportModule("QuestXP").GetQuestLogRewardXP = function(self, qid) return self and qid == 90 and 1250 or 0 end
local rep = QuestieLoader:ImportModule("QuestieReputation")
rep.GetReputationReward = function(qid) return qid == 90 and { { 47, 6.25 }, { 72, 25 }, { 93, -125 } } or {} end
rep.GetFactionName = function(id) return ({ [47] = "Ironforge", [72] = "Stormwind", [93] = "Magram Clan" })[id] end
READY = false
GetQuestLogRewardMoney = function(qid) return READY and qid == 90 and 1250 or 0 end
GetMoneyString = function(copper) return copper .. "c" end
GetNumQuestLogRewards = function(qid) return READY and qid == 90 and 1 or 0 end
GetQuestLogRewardInfo = function(i, qid) return "Fish Stew", 1, 5, 1, true, 700 end
GetNumQuestLogChoices = function(qid) return READY and qid == 90 and 3 or 0 end
GetQuestLogChoiceInfo = function(i, qid) return ({ "Long Pike", "Warm Cloak", "" })[i], 1, 1, 2, true, 800 + i end
S.UI_QuestDetails(90)''')
def gives(): return do('''local d, out = QuestiesBestiesDetails, { items = {} }
out.summary, out.rewards, out.choose = d.summary:IsShown() and d.summary:GetText() or "", d.rewards:IsShown() and d.rewards:GetText() or "", d.choose:IsShown()
for i, b in ipairs(d.items) do if b:IsShown() then out.items[#out.items + 1] = b.text:GetText() end end
return out''')
g = gives()
check("summary: Questie's text, with your name", str(g["summary"]) == "Bring 5 Shiny Scales to Far Guy. Good luck, Kaelith.", g["summary"])
line = clean(g["rewards"])
check("rewards: experience and reputation at once, a small share for an ally left out", "XP" in line and ("1250" in line or "1,250" in line) and "-125 Magram Clan" in line and "Ironforge" not in line and not list(g["items"].values()), line)
check("the game is asked for the rest", 90 in list(do('return ASKED').values()))
do('READY = true'); high = do('return QuestiesBestiesDetails:GetHeight()'); sim.pump(5); g = gives()
check("then money and items: what you get, and what you pick one of", "1250c" in clean(g["rewards"]) and [str(i) for i in g["items"].values()] == ["Fish Stew x5", "Long Pike", "Warm Cloak", "..."] and bool(g["choose"]), (clean(g["rewards"]), list(g["items"].values())))
check("the window grows with it, and the maps stay under it", do('return QuestiesBestiesDetails:GetHeight()') > high and do('local d = QuestiesBestiesDetails; return d.blocks[1]:GetTop() <= d.items[4]:GetBottom() and d.blocks[2]:GetBottom() >= d:GetBottom()'))
do('SHOWN = nil; GameTooltip.SetItemByID = function(_, id) SHOWN = id end; local b = QuestiesBestiesDetails.items[2]; b:GetScript("OnEnter")(b)')
check("hovering an item shows it", do('return SHOWN') == 801)
do('S.snaps["Brannoc Ashvale"].completed[90] = nil; S.snaps["Brannoc Ashvale"].log[90] = { title = "Long Road", objs = { "2/5 Shiny Scales" } }; S.snaps["Brannoc Ashvale"].seq = 9; S.UI_Update()')
check("the chips keep up while it's open", chips()[1] == ("Brannoc", "log"), chips())
do('S.snaps["Brannoc Ashvale"].completed[90] = true; S.snaps["Brannoc Ashvale"].log[90] = nil; S.snaps["Brannoc Ashvale"].seq = 10')
do('UIParent.GetHeight = function() return 570 end; S.UI_Update()')
check("a low screen: lower maps, so it still fits", do('return QuestiesBestiesDetails:GetHeight()') <= 570 or do('return QuestiesBestiesDetails.blocks[1].map:GetHeight()') == 90, (do('return QuestiesBestiesDetails:GetHeight()'), do('return QuestiesBestiesDetails.blocks[1].map:GetHeight()')))
do('UIParent.GetHeight = nil; S.UI_Update(); S.UI_QuestDetails(90)')

# --- the full text folds out
do('''STORY = "Far Guy has waited for his scales since spring.\\n\\nBring them before the river freezes."
GetQuestLogQuestText = function(index) if index == 7 then return STORY, "Bring 5 Shiny Scales." end end
S.UI_QuestDetails(90)''')
more = lambda: do('local d = QuestiesBestiesDetails; return { d.more:IsShown(), d.body:IsShown(), d.more:IsShown() and d.more.fold.icon:GetAtlas() or "", d.body.text:GetText() or "", d.body.scroll:IsShown(), d.more.bar:IsShown() }')
m = list(more().values()); check("full text: not there for a quest that isn't in your log", m[:2] == [False, False], m)
do('S.ReadLog = function() return { [90] = { title = "Long Road", complete = false, index = 7 } } end; S.Refresh(); S.UI_Update()'); m = list(more().values())
check("full text: once it is, there's a bar with the +, closed", m[0] and not m[1] and m[2] == "common-button-list-plus" and m[5], m)
do('HIGH = QuestiesBestiesDetails:GetHeight(); local b = QuestiesBestiesDetails.more; b:GetScript("OnClick")(b)'); m = list(more().values())
check("a click opens it: all of what the quest giver says", m[1] and m[2] == "common-button-list-minus" and str(m[3]) == str(do('return STORY')) and not m[4], m)
check("under its bar, above the rewards, and the window grows", do('local d = QuestiesBestiesDetails; return d.body:GetTop() <= d.more:GetBottom() and d.rewards:GetTop() <= d.body:GetBottom() and d:GetHeight() > HIGH'))
do('STORY = ("A long tale of scales and rivers. "):rep(120); S.UI_Update()'); m = list(more().values())
check("a very long one: the window stays on the screen, the text scrolls and the maps are low", m[4] and do('return QuestiesBestiesDetails:GetHeight() <= UIParent:GetHeight() and QuestiesBestiesDetails.blocks[1].map:GetHeight()') == 90, (do('return QuestiesBestiesDetails:GetHeight()'), do('return QuestiesBestiesDetails.blocks[1].map:GetHeight()'), m[4]))
do('local b = QuestiesBestiesDetails.body; b:GetScript("OnMouseWheel")(b, 1); UP = b.offset; b:GetScript("OnMouseWheel")(b, -1); DOWN = b.offset; b:Go(1e6); LAST = b.offset; S.UI_Update()')
check("the wheel scrolls it, no further than its end, and it stays there", do('return UP == 0 and DOWN == 24 and LAST == QuestiesBestiesDetails.body.page:GetHeight() - QuestiesBestiesDetails.body:GetHeight() and QuestiesBestiesDetails.body.offset == LAST'))
do('S.UI_QuestDetails(91)'); check("another quest that isn't in your log: gone again", list(more().values())[:2] == [False, False])
do('S.UI_QuestDetails(90)'); m = list(more().values()); check("back to this one: still open, from the top", m[1] and do('return QuestiesBestiesDetails.body.offset') == 0, m)
do('local f = QuestiesBestiesDetails.more.fold; f:GetScript("OnClick")(f)'); m = list(more().values()); check("the - closes it", m[0] and not m[1] and not m[4] and do('return QuestiesBestiesDetails:GetHeight() == HIGH or QuestiesBestiesDetails:GetHeight()') is True, m)
do('S.UI_QuestDetails(90); S.ReadLog = function() return {} end; S.Refresh()')

# the Path tab: shift-click a step, or click the card's quest name
do('S.CatchupStart("Brannoc Ashvale", 500, true); S.UI_Tab("path"); S.UI_Update()')
qid = do('''IsShiftKeyDown = function() return true end
local p = S.UI_Page("path")
for _, r in ipairs(p.rows) do if r:IsShown() and r.step and r.step.qid then r._scripts.OnMouseUp(r, "LeftButton"); IsShiftKeyDown = function() return false end; return r.step.qid end end
IsShiftKeyDown = function() return false end''')
check("Path: shift-click a step opens its details", qid is not None and do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails.qid') == qid, qid)
do('QuestiesBestiesDetails:Hide()')
cur = do('local step = S.steps[S.CurrentIndex()]; local c = S.UI_Page("path").card; c.qBtn._scripts.OnClick(c.qBtn); return step and step.qid')
check("Path: the card's quest name opens its details", cur is not None and do('return QuestiesBestiesDetails:IsShown() and QuestiesBestiesDetails.qid') == cur, cur)
check("no errors", P.errors() == 0, P.errors())
print("ALL OK" if ok else "SOME FAILED")

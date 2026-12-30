# The main window's corner grip: drag it for a bigger window (920 x 560 at first, 380 to 1300 wide, never more than the screen), and every tab
# fills the room with more rows. The size is remembered, a double-click puts the standard size back, "Less" on Path still
# shrinks it, and a locked window has no grip. At the standard size nothing looks different.
import catchlist, sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
def player(saved=""):
    sv = 'QuestiesBestiesDB = { opts = { %s } }' % saved
    return sim.Player("Kaelith Emberfall", [], [6], level=38, sv=sv, account=ACC, questie=True, tomtom=True)
SETUP = '''
local Q = QUESTIE_Q
for i = 1, 60 do Q[1000 + i] = { name = "Quest With A Name Long Enough To Be Cut Short " .. i, zoneOrSort = 500, requiredLevel = 30, questLevel = 34, startedBy = { { 10 } }, finishedBy = { { 11 } } } end
for z = 1, 14 do Q[2000 + z] = { name = "Zone Quest " .. z, zoneOrSort = 3000 + z, requiredLevel = 30, questLevel = 34, startedBy = { { 10 } }, finishedBy = { { 11 } } } end
QuestiesBestiesDB.partners = {}
for i = 1, 10 do QuestiesBestiesDB.partners[i] = { name = "Partner" .. string.char(64 + i), on = true, k1 = "a" .. i, k2 = "b" .. i, class = "HUNTER" } end
local done = {}
for i = 1, 60 do done[1000 + i] = true end
for z = 1, 14 do done[2000 + z] = true end
S.snaps["PartnerA"] = { log = {}, completed = done, rank = {}, seq = 3, at = time() - 100, level = 39, source = "live", name = "PartnerA" }
S.UI_Toggle(true)
S.CatchupStart("PartnerA", 500, true)
'''
P = player(); L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do(SETUP); catchlist.open_all(do, sim.pump)

# The window's size, and the rows each tab shows
def size(): return (round(do('return QuestiesBestiesFrame:GetWidth()')), round(do('return QuestiesBestiesFrame:GetHeight()')))
def rows(tab, field="rows"):
    do('S.UI_Tab("%s"); S.UI_Update(); S.UI_Update()' % tab)
    return do('local n = 0; for _, r in ipairs(S.UI_Page("%s").%s) do if r:IsShown() then n = n + 1 end end return n' % (tab, field))
def counts(): return {"plan": rows("catchup", "planRows"), "path": rows("path"), "sync": rows("sync")}
# Drags the corner to a size, like the game does
def drag(w, h):
    do('''local m = QuestiesBestiesFrame; local g = m.grip; g._scripts.OnMouseDown(g, "LeftButton")
m:SetSize(%d, %d); if m._scripts.OnSizeChanged then m._scripts.OnSizeChanged(m, %d, %d) end''' % (w, h, w, h))
    sim.pump(1)
    mid = size()
    do('local g = QuestiesBestiesFrame.grip; g._scripts.OnMouseUp(g, "LeftButton")')
    return mid
def corner(): return tuple(round(x) for x in do('return { QuestiesBestiesFrame:GetLeft(), QuestiesBestiesFrame:GetTop() }').values())
def overflow():
    return do('''local bad = {}
for tab, list in pairs({ catchup = "planRows", path = "rows", sync = "rows" }) do
S.UI_Tab(tab); S.UI_Update(); local page = S.UI_Page(tab)
for i, r in ipairs(page[list]) do if r:IsShown() and r:GetBottom() < page:GetBottom() + 20 then bad[#bad + 1] = tab .. i end end
end
return table.concat(bad, " ")''')

base = counts()
check("standard size at first", size() == (920, 560), size())
check("the rows it always had", base["plan"] == 17 and base["sync"] == 6, base)
check("the grip is there", do('return QuestiesBestiesFrame.grip:IsShown()'))
do('S.UI_Tab("catchup"); S.UI_Update()')

sim.pump(1)
mid = drag(500, 740)
check("while you drag, the window isn't pulled back", mid == (500, 740), mid)
check("the size stays when you let go", size() == (500, 740), size())
check("and is saved", tuple(do('return QuestiesBestiesDB.opts.size').values()) == (500, 740))
big = counts()
check("every tab shows more rows", all(big[k] > base[k] for k in base), (base, big))
check("every tab keeps the size", size() == (500, 740), size())
check("no row runs into the bottom buttons", overflow() == "", overflow())
check("the Sync list stops at the most partners you can have", big["sync"] == 10, big)
do('S.UI_Tab("catchup"); S.UI_Update()')
mid = drag(380, 740); do('S.UI_Update()')
check("it can be narrower too", mid == (380, 740) and size() == (380, 740) and overflow() == "", (size(), overflow()))
do('S.UI_Tab("catchup")'); drag(500, 740)

# Less and More on Path
do('S.UI_Tab("path"); S.UI_Update()'); BEFORE = corner(); do('local b = S.UI_Page("path").more; b._scripts.OnClick(b, "LeftButton")')
check("Less: its top left corner stays where it was", corner() == BEFORE, (BEFORE, corner()))
check("Less: small and narrow, no grip", size() == (380, 157) and not do('return QuestiesBestiesFrame.grip:IsShown()'), size())
tabs_shown = lambda: do('return QuestiesBestiesFrame.Tabs[1]:IsShown()')
check("Less: no tabs", not tabs_shown())
do('local b = S.UI_Page("path").b3; b._scripts.OnClick(b, "LeftButton")'); sim.pump(1)
check("Map from the small view: it stays small", size() == (380, 157) and do('return S.GameMapOpen()'), size()); do('WorldMapFrame._shown = false')
do('S.UI_Tab("sync")'); check("another tab: the full window, with its tabs", size() == (500, 740) and tabs_shown(), size())
do('S.UI_Tab("path")'); check("back on Path it's small again", size() == (380, 157) and not tabs_shown(), size())
do('local b = S.UI_Page("path").more; b._scripts.OnClick(b, "LeftButton")')
n = do('local n = 0; for _, r in ipairs(S.UI_Page("path").rows) do if r:IsShown() then n = n + 1 end end return n')
check("More: your size again, filled at once", size() == (500, 740) and n == big["path"], (size(), n, big["path"]))

# lock, limits, standard size
do('QuestiesBestiesDB.opts.lock = true; S.UI_ApplyOptions()')
check("a locked window has no grip", not do('return QuestiesBestiesFrame.grip:IsShown()'))
do('QuestiesBestiesDB.opts.lock = false; S.UI_ApplyOptions()')
check("unlocked: it's back", do('return QuestiesBestiesFrame.grip:IsShown()'))
sim.pump(1)
do('S.UI_Tab("catchup"); local g = QuestiesBestiesFrame.grip; g._scripts.OnMouseDown(g, "LeftButton"); g._scripts.OnMouseUp(g, "LeftButton"); g._scripts.OnMouseDown(g, "LeftButton"); g._scripts.OnMouseUp(g, "LeftButton")')
check("double-click: the standard size", size() == (920, 560) and do('return QuestiesBestiesDB.opts.size') is None, size())
check("with the rows it always had", counts() == base, (counts(), base))
check("no errors", P.errors() == 0, P.errors())

# after a relog, and with a size that no longer fits
P = player("size = { 9000, 3000 }"); L, S = P.L, P.S
do(SETUP)
check("a saved size is kept within the screen", size() == (1300, 768), size())
do('QuestiesBestiesDB.opts.scale = 1.5; S.UI_ApplyOptions()')
check("and shrinks with a bigger Window size setting", size()[1] < 768 and size()[1] >= 560, size())
P = player("mainW = 370, mainH = 640"); L, S = P.L, P.S
do(SETUP)
check("a size from before the map moved in: the standard one", size() == (920, 560), size())
P = player("size = { 480, 640 }"); L, S = P.L, P.S
do(SETUP)
check("your size is back after a relog", size() == (480, 640), size())
check("no errors after that", P.errors() == 0, P.errors())
print("ALL OK" if ok else "SOME FAILED")

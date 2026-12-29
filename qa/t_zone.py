import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
P = sim.Player("Kaelith Emberfall", [(2, "Fishy Business")], [6], level=38, sv=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('''
HERE, HERENAME = 1600, ""
C_Map.GetBestMapForUnit = function() return HERE end
C_Map.GetMapInfo = function(id)
  if id == 1500 then return { name = "Riverglades", mapType = 3, parentMapID = 13 } end
  if id == 1600 then return { name = "Riverpaw Hollow", mapType = 3, parentMapID = 13 } end
  if id == 1601 then return { name = "Hollow Mine", mapType = 6, parentMapID = 1600 } end
  if id == 13 then return { name = "Continent", mapType = 2, parentMapID = 0 } end
  if id == 1700 then return { name = "Nowhere", mapType = 3, parentMapID = 13 } end
  return nil
end
GetRealZoneText = function() return HERENAME end
GetZoneText = function() return HERENAME end
S.ReadCompleted = function() return { [6] = true } end
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb" } }
S.snaps["Brannoc Ashvale"] = { log = {}, completed = { [1] = true, [3] = true, [4] = true, [5] = true, [9] = true }, rank = {}, seq = 3, at = time() - 100, level = 39, source = "live", name = "Brannoc Ashvale" }
S.UI_Toggle(true)
''')
# The stops on the tab that are open
def stops():
    do('S.UI_Update()'); sim.pump(2); do('S.UI_Update()')
    return [str(v) for v in do('local out = {}; for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.leg and r.leg.open then out[#out + 1] = (r.text:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end end return out').values()]
legs = lambda: [str(v) for v in do('local out = {}; for i, leg in ipairs(S.CatchupPlan("Brannoc Ashvale", "all").legs or {}) do out[i] = leg.title end return out').values()]
at = lambda name: ["%d.  %s" % (legs().index(name) + 1, name)]

do('S.UI_Tab("catchup")'); stops()
check("the path goes through both zones", { "Riverglades", "Riverpaw Hollow" } <= set(legs()), legs())
check("opens on the zone you're standing in", stops() == at("Riverpaw Hollow"), stops())
do('HERE = 1500; S.UI_Tab("sync"); S.UI_Tab("catchup")'); check("the other one when you're there", stops() == at("Riverglades"), stops())
do('HERE = 1601; S.UI_Tab("sync"); S.UI_Tab("catchup")'); check("inside a cave or sub-map: still the parent zone", stops() == at("Riverpaw Hollow"), stops())
do('HERE = 4242; HERENAME = "Riverglades"; S.UI_Tab("sync"); S.UI_Tab("catchup")'); check("map unknown: matched by zone name", stops() == at("Riverglades"), stops())
do('HERE = 1700; HERENAME = "Nowhere"; S.UI_Tab("sync"); S.UI_Tab("catchup")'); check("nothing to catch up where you stand: the first stop", stops() == ["1.  " + legs()[0]], stops())

# one you open or close by hand stays that way
do('HERE = 1600; HERENAME = ""; S.UI_Tab("sync"); S.UI_Tab("catchup")'); stops()
click = lambda name: do('for _, r in ipairs(S.UI_Page("catchup").planRows) do if r:IsShown() and r.leg and r.text:GetText():find("%s", 1, true) then r:Click() return end end' % name)
click("Riverglades"); check("a click opens another one too", sorted(stops()) == sorted(at("Riverpaw Hollow") + at("Riverglades")), stops())
click("Riverpaw Hollow"); check("and closes one", stops() == at("Riverglades"), stops())
do('HERE = 1500; S.UI_ZoneChanged(); HERE = 1600; S.UI_ZoneChanged()'); check("which stays so when you walk around", stops() == at("Riverglades"), stops())
do('S.UI_Page("catchup").unfolded = {}')

# walking into a new zone with the tab open; the real event, with the 1s settle. A flight path doesn't open them all one by one
do('HERE = 1500; S.UI_ZoneChanged()'); check("walking into a new zone opens that stop", stops() == at("Riverglades"), stops())
do('HERE = 1600'); P.fire("ZONE_CHANGED_NEW_AREA"); sim.pump(2); check("ZONE_CHANGED_NEW_AREA does it after a moment", stops() == at("Riverpaw Hollow"), stops())
do('HERE = 1500; UnitOnTaxi = function() return true end'); P.fire("ZONE_CHANGED_NEW_AREA"); sim.pump(2); check("not while on a flight path", stops() == at("Riverpaw Hollow"), stops())
do('UnitOnTaxi = function() return false end; S.UI_Toggle(false); S.UI_Toggle(true)'); check("hidden window: reopening does it too", stops() == at("Riverglades"), stops())
check("no Lua errors", P.errors() == 0, P.errors())
# only quests they turned in, unless the option says otherwise
do('S.snaps["Brannoc Ashvale"].log = { [8] = { title = "A Very Long Quest Name That Goes On And On", complete = false, objs = {} } }; S.snaps["Brannoc Ashvale"].seq = 4')
def has(q): return do('for _, z in ipairs(S.CatchupZones("Brannoc Ashvale")) do for _, id in ipairs(z.quests) do if id == %d then return true end end end return false' % q)
check("a quest only in their log is left out", has(8) == False)
check("turned-in quests still listed", has(9) == True)
do('QuestiesBestiesDB.opts.catchupLog = true')
check("option on: their in-log quest comes back", has(8) == True)
do('QuestiesBestiesDB.opts.catchupLog = nil')
check("option off again: gone", has(8) == False)
print("ALL OK" if ok else "FAILED")

# Catch-up's Lvl column shows the quest's own level in the game's difficulty colour, like the quest log: red, orange,
# yellow, green, grey. The game's GetQuestDifficultyColor when there is one, else the same steps with its grey range.
# A quest that scales with you shows the level it needs, plain.
import catchlist, sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
P = sim.Player("Kaelith Emberfall", [], [6], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
do('QuestiesBestiesDB.opts = QuestiesBestiesDB.opts or {}; QuestiesBestiesDB.opts.catchupHideGrey, QuestiesBestiesDB.opts.catchupHideUnavailable = false, false')     # both on by default
# you're level 38; grey is more than 8 levels under you
do('''
local Q = QUESTIE_Q
local function add(id, name, need, level) Q[id] = { name = name, zoneOrSort = 500, requiredLevel = need, questLevel = level, startedBy = { { 10 } }, finishedBy = { { 10 } } } end
add(70, "Red Peril", 36, 43)
add(71, "Orange Trouble", 36, 41)
add(72, "Even Match", 34, 36)
add(73, "Green Errand", 28, 33)
add(74, "Grey Chore", 20, 25)
add(75, "Scaling Task", 20, -1)
add(76, "Far Ahead", 41, 46)
UnitQuestTrivialLevelRange = function() return 8 end
GetQuestDifficultyColor = nil
S.ReadCompleted = function() return { [6] = true } end
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb", class = "HUNTER" } }
local done = {}
for id = 70, 76 do done[id] = true end
S.snaps["Brannoc Ashvale"] = { log = {}, completed = done, rank = {}, seq = 3, at = time() - 100, level = 39, source = "live", name = "Brannoc Ashvale" }
'''); catchlist.open_all(do, sim.pump)

# The level behind each quest's name on the tab: { qid = text }, from the top and the bottom of the list
def lvls():
    out = {}; do('S.UI_Update()'); sim.pump(1)
    for offset in (0, 999):
        rows = do('''local p = S.UI_Page("catchup"); p.offset = %d; S.UI_Update()
local out = {}; for _, r in ipairs(p.planRows) do if r:IsShown() and r.it and not r.chainRow then out[r.it.qid] = (r.lvl:GetText() or ""):match("^%%((.*)%%)$") or "" end end return out''' % offset)
        out.update({int(k): str(v) for k, v in rows.items()})
    return out

v = lvls()
check("5 levels above you: red", v.get(70) == "|cffff1a1a43|r", v.get(70))
check("3 above: orange", v.get(71) == "|cffff804041|r", v.get(71))
check("2 under: yellow", v.get(72) == "|cffffd10036|r", v.get(72))
check("5 under: green", v.get(73) == "|cff40bf4033|r", v.get(73))
check("more than 8 under: grey", v.get(74) == "|cff80808025|r", v.get(74))
check("a quest that scales with you: the level it needs, plain", v.get(75) == "20", v.get(75))
check("level too high: the quest's own level (46), not the 41 it needs", v.get(76) == "|cffff1a1a46|r", v.get(76))

do('S.ColorBlind = function() return true end')
v = lvls()
check("colour-blind: level too high keeps its '!'", v.get(76) == "|cffff1a1a46!|r", v.get(76))
do('S.ColorBlind = function() return false end')

# the game's own colours win when the client has them
do('GetQuestDifficultyColor = function(level) return { r = 0, g = 0, b = 1 } end; S.snaps["Brannoc Ashvale"].seq = 4')
v = lvls()
check("GetQuestDifficultyColor is used when the client has it", v.get(73) == "|cff0000ff33|r", v.get(73))
do('GetQuestDifficultyColor = function() error("not now") end; S.snaps["Brannoc Ashvale"].seq = 5')
v = lvls()
check("...and if it errors, the same steps as the game", v.get(73) == "|cff40bf4033|r", v.get(73))

# ---------- the zones on the game's map tab: the levels of the quests there after the zone's name, coloured by the one nearest your level
do('''
local Q = QUESTIE_Q
local function add(id, zone, level) Q[id] = { name = "Q" .. id, zoneOrSort = zone, requiredLevel = 10, questLevel = level, startedBy = { { 10 } }, finishedBy = { { 10 } } } end
add(80, 700, 25); add(81, 800, 43); add(82, 800, 50); add(83, 900, -1); add(84, 910, 20); add(85, 910, 33); add(86, 920, 10); add(87, 920, 60)
local names = { [500] = "Westfall", [700] = "Elwynn Forest", [800] = "Winterspring", [900] = "Odd Place", [910] = "The Deadmines (dungeon)", [920] = "Stormwind City" }
S.CatchupZoneName = function(area) return names[area] or ("Zone " .. area) end
local done = S.snaps["Brannoc Ashvale"].completed
for id = 80, 87 do done[id] = true end
S.snaps["Brannoc Ashvale"].seq = 6
''')
def names():
    return {v.split(" (")[0]: v for v in (str(v).split("|cffe6deca  ")[0] for v in do('local out = {}; for i, p in ipairs(S.UI_GameMap(1).places) do out[i] = p.quest end return out').values())}
z = names()
check("lowest to highest, yellow when a quest there fits you", z.get("Westfall") == "Westfall (|cffffd10025-46|r)", z.get("Westfall"))
check("one level: just that one; grey when it's all grey", z.get("Elwynn Forest") == "Elwynn Forest (|cff80808025|r)", z.get("Elwynn Forest"))
check("all above you: red", z.get("Winterspring") == "Winterspring (|cffff1a1a43-50|r)", z.get("Winterspring"))
check("only quests that scale with you: no levels", z.get("Odd Place") == "Odd Place", z.get("Odd Place"))
check("a dungeon: inside the same parentheses, green for the 33", z.get("The Deadmines") == "The Deadmines (dungeon, |cff40bf4020-33|r)", z.get("The Deadmines"))
check("far apart with nothing near you: the nearest one's colour, not yellow", z.get("Stormwind City") == "Stormwind City (|cffff1a1a10-60|r)", z.get("Stormwind City"))
do('MYLEVEL = 45')
z = names()
check("a few levels later the colours follow", z.get("Winterspring") == "Winterspring (|cffffd10043-50|r)" and z.get("The Deadmines") == "The Deadmines (dungeon, |cff80808020-33|r)", (z.get("Winterspring"), z.get("The Deadmines")))
do('MYLEVEL = 38; QuestiesBestiesDB.opts.catchupHideGrey = true')
check("hidden low-level quests don't count", names().get("Westfall") == "Westfall (|cffffd10033-46|r)", names().get("Westfall"))
check("no errors", P.errors() == 0, P.errors())
print("ALL OK" if ok else "SOME FAILED")

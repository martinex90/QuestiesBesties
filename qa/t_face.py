# Female portraits (0.2.41): profile picker has a second row, FACE travels after PROF.
import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
FRIEND = 'C_FriendList = { GetNumFriends = function() return 1 end, GetFriendInfoByIndex = function() return { name = "%s", connected = true } end }'
R = sim.Player("Kaelith Emberfall", [(188, "a")], [185], account=ACC, pre=FRIEND % "Brannoc Ashvale")
L = sim.Player("Brannoc Ashvale", [(200, "b")], [185], account=ACC, pre=FRIEND % "Kaelith Emberfall")
R.S.AddPartner("Brannoc Ashvale", True); L.S.AddPartner("Kaelith Emberfall", True)
sim.pump(60)
fem = lambda: L.L.eval('function(S) local p = S.profiles["Kaelith Emberfall"]; return p and p.female end')(L.S)
check("male by default", not fem())
R.L.eval('function(S) S.UI_Profile() end')(R.S)
n = R.L.eval('function(S) return #QuestiesBestiesProfile.raceBtns end')(R.S)
nr = R.L.eval('function(S) return #S.RACES end')(R.S)
check("two rows of faces", n == 2 * nr, (n, nr))
# click the female Troll
R.L.eval('function(S) for _, b in ipairs(QuestiesBestiesProfile.raceBtns) do if b.race == "Troll" and b.female then b:GetScript("OnClick")(b) end end end')(R.S)
sim.pump(5)
check("profile saved as female Troll", R.L.eval('function(S) local p = S.Profile(); return p.race == "Troll" and p.female == true end')(R.S))
check("only that button is selected", R.L.eval('function(S) local c = 0; for _, b in ipairs(QuestiesBestiesProfile.raceBtns) do if b.sel:IsShown() then c = c + (b.female and b.race == "Troll" and 1 or 100) end end; return c end')(R.S) == 1)
check("partner sees female", fem() is True)
check("a later PROF keeps it", (L.L.eval('function(S) return S.profiles["Kaelith Emberfall"].race end')(L.S) == "Troll"))
R.L.eval('function(S) for _, b in ipairs(QuestiesBestiesProfile.raceBtns) do if b.race == "Orc" and not b.female then b:GetScript("OnClick")(b) end end end')(R.S)
sim.pump(5)
check("back to male Orc", not fem() and L.L.eval('function(S) return S.profiles["Kaelith Emberfall"].race end')(L.S) == "Orc")
# female atlas tried first
got = R.L.eval('''function(S) local t = UIParent:CreateTexture(); local seen = {}
  local orig = t.SetAtlas; t.SetAtlas = function(self, n) seen[#seen + 1] = n; return orig(self, n) end
  S.SetFace(t, "Troll", true); return seen[1] end''')(R.S)
check("female atlas asked for first", got == "raceicon-troll-female", got)

# a woman's picture for a woman, without picking one
R.L.eval('function(S) UnitSex = function() return 3 end; UnitRace = function() return "Night Elf", "NightElf" end; QuestiesBestiesDB.profile = nil; S.SendProfile() end')(R.S)
sim.pump(5)
mine = lambda: tuple(R.L.eval('function(S) local p = S.Profile(); return p.race, p.female or false, p.picked or false end')(R.S))
theirs = lambda: tuple(L.L.eval('function(S) local r, f = S.PartnerFace("Kaelith Emberfall"); return r, f or false end')(L.S))
check("a female Night Elf starts with a female Night Elf", mine() == ("NightElf", True, False) and theirs() == ("NightElf", True), (mine(), theirs()))
click = lambda race, female: (R.L.eval('function(S, race, female) for _, b in ipairs(QuestiesBestiesProfile.raceBtns) do if b.race == race and b.female == female then b:GetScript("OnClick")(b) end end end')(R.S, race, female), sim.pump(5))
# the game says by the character id what a partner is
HER = str(R.L.globals().MYGUID)
L.L.execute('local real = GetPlayerInfoByGUID; GetPlayerInfoByGUID = function(g) if g == "%s" then return "Hunter", "HUNTER", "Night Elf", "NightElf", 3, "Kaelith Emberfall", "" end return real(g) end' % HER)
L.L.eval('function(S, id) local p = S.FindPartner("Kaelith Emberfall"); p.guid, p.looks = id, nil end')(L.S, HER)
click("NightElf", False); check("she picks the male one: that's what both see", mine() == ("NightElf", False, True) and theirs() == ("NightElf", False), (mine(), theirs()))
click("Orc", False); check("or an Orc", theirs() == ("Orc", False), theirs())
old = lambda race, f: L.L.eval('function(S, race, f) S.profiles["Kaelith Emberfall"] = { name = "Kaelith", race = race, color = "gold", female = f } end')(L.S, race, f)
old("NightElf", None); check("a copy that never said she's a woman: the game does", theirs() == ("NightElf", True), theirs())
old("Orc", None); check("a picture of another race was picked", theirs() == ("Orc", False), theirs())
L.L.eval('function(S) S.profiles["Kaelith Emberfall"] = nil end')(L.S); check("no profile yet: her own race instead of a Troll", theirs() == ("NightElf", True), theirs())
L.L.eval('function(S) S.FindPartner("Kaelith Emberfall").looks = nil; GetPlayerInfoByGUID = function() end end')(L.S); check("the game doesn't know her yet: no error", theirs() == ("Troll", False), theirs())

# the game's own picture, helm and all: yours always, a partner's once the game has seen them
do = lambda P, code: P.L.eval("function(S) " + code + " end")(P.S)
L.L.execute('UNITS = {}; local real = UnitGUID; UnitGUID = function(u) return UNITS[u] or real(u) end')
do(L, 'S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update()')
ME = str(L.L.globals().MYGUID)
fire = lambda ev, unit="nil": do(L, 'for _, f in ipairs(FRAMES or {}) do local on = f._events and f._events["%s"] and f:GetScript("OnEvent"); if on then on(f, "%s", %s) end end' % (ev, ev, unit))
row = lambda: do(L, 'for _, r in ipairs(S.UI_Page("sync").rows) do if r:IsShown() and r.p and r.p.name == "Kaelith Emberfall" then return { drawn = r.face:IsShown(), real = r.picture ~= nil and r.picture:IsShown(), who = r.picture and r.picture._portrait, square = r.picture and r.picture._square } end end')
do(L, 'S.profiles["Kaelith Emberfall"] = { name = "Kaelith", race = "NightElf", color = "gold" }; S.FindPartner("Kaelith Emberfall").guid = "%s"; S.UI_Update()' % HER)
L.L.execute('local real = GetPlayerInfoByGUID; GetPlayerInfoByGUID = function(g) if g == "%s" then return "Hunter", "HUNTER", "Night Elf", "NightElf", 3, "Kaelith Emberfall", "" end return real(g) end' % HER)
check("you: the game's picture of your character", do(L, 'return S.UI_Page("sync").me.face._portrait') == ME)
check("a partner the game hasn't seen: the drawn one", row().drawn and not row().real)
L.L.execute('UNITS.target = "Player-6800-00000001"'); fire("PLAYER_TARGET_CHANGED"); check("somebody else: nothing", not row().real)
L.L.execute('UNITS.target = "%s"' % HER); fire("PLAYER_TARGET_CHANGED"); check("target her: her own", row().real and not row().drawn and row().who == HER and row().square, dict(row().items()))
L.L.execute('UNITS.target = nil'); fire("PLAYER_TARGET_CHANGED"); do(L, 'S.UI_Update()'); check("it stays when she's gone", row().real)
do(L, 'S.profiles["Kaelith Emberfall"].picked = true; S.UI_Update()'); check("she picked a drawn one: that one", row().drawn and not row().real)
do(L, 'S.profiles["Kaelith Emberfall"].picked = nil; S.profiles["Kaelith Emberfall"].race = "Orc"; S.UI_Update()'); check("a Night Elf shown as an Orc picked that, whatever her version", row().drawn and not row().real)
do(L, 'S.profiles["Kaelith Emberfall"].race = "NightElf"; S.UI_Update()'); check("and back", row().real)
fire("PORTRAITS_UPDATED"); do(L, 'S.UI_Update()'); check("the game lost its pictures: the drawn one", row().drawn and not row().real)
L.L.execute('IsInRaid = function() return false end; GetNumGroupMembers = function() return 2 end; UNITS.party1 = "%s"' % HER); fire("GROUP_ROSTER_UPDATE"); sim.pump(2); check("in your group: her own again", row().real)
L.L.execute('SECRET = {}; issecretvalue = function(v) return v == SECRET end; UNITS.mouseover = SECRET'); fire("UPDATE_MOUSEOVER_UNIT"); check("where the game hides who's who: left alone", L.errors() == 0)
# another partner on her row: her picture doesn't stay behind
do(L, 'table.insert(S.Partners(), 1, { name = "Aaron Vale", on = true, k1 = "x", k2 = "y" }); S.UI_Update()'); n = do(L, 'local n = 0; for _, r in ipairs(S.UI_Page("sync").rows) do if r:IsShown() and r.picture and r.picture:IsShown() then n = n + 1; if r.p.name ~= "Kaelith Emberfall" then n = n + 100 end end end return n')
check("her picture moves along with her", n == 1 and row().real, n)
do(L, 'S.UI_Profile()'); own = lambda: do(L, 'return { QuestiesBestiesProfile.own:IsShown(), QuestiesBestiesProfile.preview.face._atlas or "", S.Profile().picked or false }')
check("your profile: no button while it's the real one", not own()[1])
do(L, 'for _, b in ipairs(QuestiesBestiesProfile.raceBtns) do if b.race == "Orc" and b.female then b:GetScript("OnClick")(b) end end'); check("pick a drawn one: the button is there", own()[1] and own()[3] and "orc" in own()[2], list(own().values()))
do(L, 'local b = QuestiesBestiesProfile.own; b:GetScript("OnClick")(b)'); check("'My character' goes back", not own()[1] and not own()[3] and do(L, 'return S.Profile().race') == "Troll", list(own().values()))
check("no Lua errors", R.errors() + L.errors() == 0, (R.errors(), L.errors()))
print("ALL OK" if ok else "SOME FAILED")

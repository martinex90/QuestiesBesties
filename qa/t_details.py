# App partner list details (0.2.46, handoff section 11): level, class, race, sterling for you; level, class, race, seen per partner.
import sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
FRIEND = 'C_FriendList = { GetNumFriends = function() return 1 end, GetFriendInfoByIndex = function() return { name = "%s", connected = true } end }'
R = sim.Player("Kaelith Emberfall", [(188, "a")], [185], account=ACC, pre=FRIEND % "Brannoc Ashvale")
L = sim.Player("Brannoc Ashvale", [(200, "b")], [185], account=ACC, pre=FRIEND % "Kaelith Emberfall")
L.lua('UnitRace = function() return "Night Elf", "NightElf" end; UnitClass = function() return "Shaman", "SHAMAN" end')
R.S.AddPartner("Brannoc Ashvale", True); L.S.AddPartner("Kaelith Emberfall", True)
sim.pump(60)
p = lambda k: R.L.eval('function(S, k) return S.FindPartner("Brannoc Ashvale")[k] end')(R.S, k)
check("partner: level, class and race from their message", p("lvl") == L.ev('UnitLevel("player")') and p("class") == "SHAMAN" and p("race") == "Night Elf", (p("lvl"), p("class"), p("race")))
# a forged CHAR from a stranger changes nothing
X = sim.Player("Some Stranger", [(1, "a")], [], account=ACC)
X.lua('SEND("QuestiesBesties", "CHAR\\t60\\tWARRIOR\\tOrc", "WHISPER", "Kaelith Emberfall")'); sim.pump(3)
check("strangers can't set details", R.L.eval('function(S) return S.FindPartner("Some Stranger") == nil end')(R.S))
check("no Lua errors", R.errors() + L.errors() + X.errors() == 0, (R.errors(), L.errors(), X.errors()))
print("ALL OK" if ok else "SOME FAILED")
